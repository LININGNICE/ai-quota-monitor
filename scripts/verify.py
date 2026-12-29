#!/usr/bin/env python3
"""独立核对应用的数字。

不使用应用的任何代码：直接从各家的原始记录、系统进程和官方命令重新统计，再与应用的结果比较。
只读取用量字段，不输出对话内容；应用使用临时数据目录，不影响正在使用的数据。

用法：python3 scripts/verify.py [应用可执行文件路径]
"""

import calendar
import json
import math
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from datetime import datetime, timedelta
from functools import partial
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent.parent
EXECUTABLE = "AI 额度监测.app/Contents/MacOS/ClaudeUsageMonitor"
# 刚打包的优先，没有时核对已经安装的。
APPS = (ROOT / "dist" / EXECUTABLE, Path("/Applications") / EXECUTABLE)
CLAUDE = Path(os.environ.get("CLAUDE_CONFIG_DIR", Path.home() / ".claude"))
CODEX = Path.home() / ".codex"
ANTIGRAVITY = [Path.home() / ".gemini" / name / "brain" for name in ("antigravity", "antigravity-cli")]
DEEPSEEK = Path.home() / ".dsh/storages/session_projcache/sessions"
VENDORS = ("claude", "gpt", "gemini", "deepseek")
TOLERANCE = 0.005
QUOTA_TOLERANCE = 1.0
RESET_TOLERANCE = 120
PACE_TOLERANCE = 0.01
HOUR = 3600
RECORD_DAYS = 30
HISTORY_DAYS = 38
LATE_SECONDS = 600
TASK_DAYS = 7
MINIMUM_TASK_HOURS = 3
ON_TIME = (97, 103)
INDEX_LIMIT_SECONDS = 120
ACTIVE_SECONDS = 15 * 60
RUNNING_ATTEMPTS = 8
QUOTA_SECONDS = 240
WINDOW_HOURS = {"session": 5, "week": 168}
MINIMUM_PERCENT, RELIABLE_PERCENT = 3, 10
RESET_JITTER = 300
MAX_TEXT_LENGTH = 500
WORKERS = 8
MILLION = 1_000_000
TOKEN_KEYS = ("input", "output", "cacheRead", "cacheWrite5m", "cacheWrite1h")
NETWORK_PATTERN = re.compile(r"URLSession|NWConnection|URLRequest|CFSocket|import Network\b|CFStreamCreatePair")
TEXT_COLUMNS = {
    "files": ["path", "state"],
    "actors": ["session", "agent", "project", "agent_type"],
    "events": ["message_id", "request_id", "model"],
    "titles": ["session", "title"],
    "readings": ["window_id"],
}
HISTORY_COLUMNS = {"samples": ["window_id"], "latest_by_vendor": ["vendor", "snapshot"]}
SECRET_PATTERN = re.compile(r"auth\.json|oauth_creds|credentials\.json|access_token|refresh_token|SecItem", re.IGNORECASE)
# Codex 记录接着往下读时要用到的信息，只有编号、模型和路径。
STATE_KEYS = {"session", "agent", "agentType", "project", "model", "isFast"}

# 官方价格（美元/百万 token，2026-12）：输入、输出、缓存读、5 分钟缓存写、1 小时缓存写。
PRICES = {
    "claude-fable-5-2": (8, 40, 0.20, 10, 16),
    "claude-opus-5-6": (4, 20, 0.20, 5, 8),
    "claude-opus-5-5": (4, 20, 0.20, 5, 8),
    "claude-sonnet-5-6": (2, 10, 0.10, 2.5, 4),
    "claude-sonnet-5-5": (2, 10, 0.10, 2.5, 4),
    "claude-haiku-5-5": (0.10, 0.50, 0.01, 0.125, 0.20),
    "gpt-6.3-astra": (8, 40, 0.40, 10, 20),
    "gpt-6.2-astra": (8, 40, 0.40, 10, 20),
    "gpt-6.2-sol": (2, 10, 0.10, 2.5, 5),
    "gpt-6.1-sol": (2, 10, 0.10, 2.5, 5),
    "gpt-6-luna": (0.10, 0.50, 0.01, 0.125, 0.25),
    "gemini-4-carbon": (4, 20, 0.20, 4, 4),
    "gemini-4-neon": (3, 15, 0.15, 3, 3),
    "gemini-4-hydrogen": (1.50, 7.50, 0.075, 1.50, 1.50),
    "gemini-helium": (1.50, 7.50, 0.075, 1.50, 1.50),
    "deepseek-flash": (0.15, 0.60, 0.003, 0.15, 0.15),
}
# 长提示词的价格：模型前缀 → (超过多少 token, 各项价格)。GPT 是输入翻倍、输出 1.5 倍。
LONG_PRICES = {
    "claude-haiku-5-5": (100_000, (0.50, 2.50, 0.05, 0.625, 1)),
    "gpt-6.3-astra": (272_000, (16, 60, 0.80, 20, 40)),
    "gpt-6.2-astra": (272_000, (16, 60, 0.80, 20, 40)),
    "gpt-6.2-sol": (272_000, (4, 15, 0.20, 5, 10)),
    "gpt-6.1-sol": (272_000, (4, 15, 0.20, 5, 10)),
    "gpt-6-luna": (272_000, (0.20, 0.75, 0.02, 0.25, 0.50)),
}
FAST_MULTIPLIER = 2
THIRD_PARTY = "antigravity:"
# 压缩过的 Codex 记录由 node 解压，只留下需要的几种行。
NODE = shutil.which("node") or str(Path.home() / ".local/node/bin/node")
CODEX_KINDS = ("token_usage_record", "token_count", "turn_context", "thread_settings_applied", "session_meta")
NODE_SCRIPT = """
const fs = require('fs'), zlib = require('zlib');
const kinds = JSON.parse(process.argv[1]).map(kind => `"type":"${kind}"`);
for (const path of fs.readFileSync(0, 'utf8').split('\\n').filter(Boolean)) {
  const data = fs.readFileSync(path);
  const text = (path.endsWith('.zst') ? zlib.zstdDecompressSync(data) : data).toString('utf8');
  const wanted = line => { const head = line.slice(0, 512); return kinds.some(kind => head.includes(kind)); };
  const lines = text.split('\\n').filter(wanted);
  process.stdout.write(JSON.stringify([path, lines]) + '\\n');
}
"""


def run_app(app, data_dir, section):
    env = {**os.environ, "CUM_DATA_DIR": str(data_dir)}
    result = subprocess.run([str(app), "--self-check", section], env=env, capture_output=True, text=True, timeout=420)
    if result.returncode != 0:
        raise RuntimeError(f"应用自检失败：{result.stderr.strip()}")
    return json.loads(result.stdout)[section]


# ---------- 用量 ----------


def parse_time(text):
    base, _, fraction = text.rstrip("Z").partition(".")
    return calendar.timegm(time.strptime(base, "%Y-%m-%dT%H:%M:%S")) + float(f"0.{fraction or 0}")


def scan_file(path, until):
    """返回 {(消息编号, 请求编号): [时间, 模型, 是否快速模式, 会话, 五种 token, 子 Agent]}；忽略 until 之后写入的行。"""
    found = {}
    with open(path, "rb") as stream:
        for line in stream:
            if b'"type":"assistant"' not in line or b'"usage"' not in line:
                continue
            try:
                record = json.loads(line)
            except ValueError:
                continue
            message = record.get("message") if isinstance(record, dict) else None
            if record.get("type") != "assistant" or not isinstance(message, dict):
                continue
            usage, model = message.get("usage"), message.get("model")
            if not usage or not message.get("id") or model == "<synthetic>" or "timestamp" not in record:
                continue
            at = parse_time(record["timestamp"])
            if at >= until:
                continue
            writes = usage.get("cache_creation") or {"ephemeral_5m_input_tokens": usage.get("cache_creation_input_tokens")}
            tokens = [
                usage.get("input_tokens"), usage.get("output_tokens"), usage.get("cache_read_input_tokens"),
                writes.get("ephemeral_5m_input_tokens"), writes.get("ephemeral_1h_input_tokens"),
            ]
            entry = [
                at, re.sub(r"(\[1m\]|-\d{8})+$", "", model),
                usage.get("speed") == "fast", record.get("sessionId"), [value or 0 for value in tokens],
                record.get("agentId"),
            ]
            merge(found, (message["id"], record.get("requestId") or ""), entry)
    return found


def merge(target, key, entry):
    old = target.get(key)
    if old is None:
        target[key] = entry
        return
    # 同一请求可能被复制到另一个会话：归给时间更早的一方，同时刻归给编号较小的会话。
    earliest = min(old, entry, key=lambda item: (item[0], item[3] or ""))
    target[key] = earliest[:4] + [[max(a, b) for a, b in zip(old[4], entry[4])]] + earliest[5:]


def cost_of(model, fast, tokens):
    model = model[len(THIRD_PARTY):] if model.startswith(THIRD_PARTY) else model
    prices = PRICES.get(model)
    if prices is None:
        return None
    threshold, long_prices = LONG_PRICES.get(model, (math.inf, None))
    if not fast and tokens[0] + sum(tokens[2:]) > threshold:
        prices = long_prices
    total = sum(count * price for count, price in zip(tokens, prices)) / MILLION
    return total * FAST_MULTIPLIER if fast else total


def vendor_of(model):
    """用的是哪一家的额度。"""
    prefixes = (
        (THIRD_PARTY, "gemini"), ("gemini", "gemini"), ("gpt", "gpt"), ("codex", "gpt"), ("deepseek", "deepseek"))
    return next((vendor for prefix, vendor in prefixes if model.startswith(prefix)), "claude")


def scan_codex(paths, until):
    """返回 (请求, 额度读数)；读数是 [时间, 窗口分钟数, 百分比, 重置时间]。"""
    found, readings = {}, []
    result = subprocess.run(
        [NODE, "-e", NODE_SCRIPT, json.dumps(CODEX_KINDS)], input="\n".join(paths), capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(f"没能解压 Codex 记录：{result.stderr.strip()[-200:]}")
    for output in result.stdout.splitlines():
        session, agent, model, fast = None, None, "", False
        for line in json.loads(output)[1]:
            try:
                record = json.loads(line)
            except ValueError:
                continue
            payload = record.get("payload")
            kind = record.get("type") if record.get("type") in CODEX_KINDS else (payload or {}).get("type")
            if kind == "session_meta" and session is None:
                session = payload.get("session_id") or payload["id"]
                agent = payload["id"] if session != payload["id"] else None
            elif kind == "turn_context":
                model = payload.get("model") or model
            elif kind == "thread_settings_applied":
                settings = payload.get("thread_settings") or {}
                model, fast = settings.get("model") or model, settings.get("service_tier") == "priority"
            elif kind == "token_usage_record":
                at, usage = parse_time(record["timestamp"]), payload["usage"]
                cached, written = usage.get("cached_input_tokens") or 0, usage.get("cache_write_input_tokens") or 0
                tokens = [usage["input_tokens"] - cached - written, usage["output_tokens"], cached, written, 0]
                if at < until:
                    entry = [at, (payload.get("model") or model).lower(), fast, session, tokens, agent]
                    merge(found, (payload["response_id"], ""), entry)
            elif kind == "token_count" and (payload.get("rate_limits") or {}).get("limit_id") == "codex":
                for window in (payload["rate_limits"].get("primary"), payload["rate_limits"].get("secondary")):
                    if window and window.get("resets_at"):
                        at = parse_time(record["timestamp"])
                        readings.append([at, window["window_minutes"], window["used_percent"], window["resets_at"]])
    return found, readings


def scan_antigravity(path, until):
    found, conversation, model = {}, path.parts[path.parts.index("brain") + 1], "gemini"
    for line in path.read_bytes().splitlines():
        if b'"input_tokens"' not in line:
            continue
        try:
            step = json.loads(line)
        except ValueError:
            continue
        if step.get("model"):
            model = re.sub(r"(-tiered)?-(minimal|low|medium|high|xhigh|max)$", "", step["model"].lower())
            model = model if model.startswith("gemini") else THIRD_PARTY + model
        at = parse_time(step["created_at"])
        if at < until:
            tokens = [step.get(key) or 0 for key in ("input_tokens", "output_tokens", "cache_read_tokens")] + [0, 0]
            found[(f"agy:{conversation}", str(step["step_index"]))] = [at, model, False, conversation, tokens, None]
    return found


def scan_deepseek(path, until):
    """这家只有会话合计；高峰时段（UTC 工作日 1–4 点、6–10 点）加倍计价。"""
    record = json.loads(path.read_text())["record"]
    rows = record["rows"]
    totals = ((rows.get("tokenUsage") or {}).get("val") or {}).get("totals") or {}
    names = ("uncachedInputTokens", "outputTokens", "cacheReadTokens", "cacheWriteTokens")
    tokens = [totals.get(name) or 0 for name in names] + [0]
    last = ((rows.get("timeContext") or {}).get("val") or {}).get("lastMessageTime")
    at = (last or record["identity"].get("createdAt") or 0) / 1000
    if not sum(tokens) or at >= until:
        return {}
    model = (((rows.get("modelSelection") or {}).get("val") or {}).get("lastUsed") or {}).get("model") or "deepseek"
    moment = time.gmtime(at)
    peak = moment.tm_wday < 5 and (1 <= moment.tm_hour < 4 or 6 <= moment.tm_hour < 10)
    return {(f"deepseek:{path.stem}", ""): [at, model.lower(), peak, path.stem, tokens, None]}


def recent(paths, start):
    return [path for path in paths if path.stat().st_mtime >= start]


def recount_others(start, until):
    """返回 Codex、Antigravity 和 DeepSeek 的请求，以及 Codex 记录里的额度读数。"""
    codex = [
        str(path) for folder in ("sessions", "archived_sessions") for pattern in ("*.jsonl", "*.jsonl.zst")
        for path in recent((CODEX / folder).rglob(pattern), start)
    ]
    antigravity = [
        path for folder in ANTIGRAVITY
        for path in recent(folder.glob("*/.system_generated/logs/transcript.jsonl"), start)
    ]
    events, readings = {}, []
    # 一次交给 node 几十个文件，大小文件错开分到各组。
    codex.sort(key=os.path.getsize, reverse=True)
    chunks = [codex[index::WORKERS * 4] for index in range(WORKERS * 4)]
    with ThreadPoolExecutor(WORKERS) as pool:
        for found, limits in pool.map(partial(scan_codex, until=until), [chunk for chunk in chunks if chunk]):
            readings += limits
            for key, entry in found.items():
                merge(events, key, entry)
    for path in antigravity:
        events.update(scan_antigravity(path, until))
    for path in recent(DEEPSEEK.rglob("*.json"), start):
        events.update(scan_deepseek(path, until))
    return events, readings


def recount_claude(start, until):
    files = [path for path in (CLAUDE / "projects").rglob("*.jsonl") if path.stat().st_mtime >= start]
    files.sort(key=lambda path: path.stat().st_size, reverse=True)
    events = {}
    with ProcessPoolExecutor(WORKERS) as pool:
        for found in pool.map(partial(scan_file, until=until), files):
            for key, entry in found.items():
                merge(events, key, entry)
    return events


def recount_as_read(data_dir, start):
    """按应用读取的那一刻重新统计，返回请求列表、「有没有漏读」的核对结果和 Codex 的额度读数。

    应用读完以后还会有新记录写入，所以以它读到的最后一条为界。Claude Code 写入文件的时间会比记录自己的
    时间晚，有时超过一分钟，所以最近 10 分钟内应用还没读到的请求不计入，更早的必须一条不漏。
    """
    database = sqlite3.connect(f"file:{data_dir / 'usage.sqlite'}?mode=ro", uri=True)
    known = set(database.execute("SELECT message_id, request_id FROM events"))
    last = database.execute("SELECT MAX(ts) FROM events").fetchone()[0] / 1000
    with ThreadPoolExecutor(1) as pool:
        others = pool.submit(recount_others, start, last + 0.001)
        records = recount_claude(start, last + 0.001)
        more, readings = others.result()
    records.update(more)
    settled = last - LATE_SECONDS
    missed = sum(1 for key, entry in records.items() if key not in known and start <= entry[0] < settled)
    found = [entry for key, entry in records.items() if key in known or entry[0] < settled]
    return found, ("漏读的请求", f"{missed} 个", "0 个", missed == 0), readings


def check_usage(app, data_dir):
    seconds = run_app(app, data_dir, "usage")["indexSeconds"]
    # 首次索引要十几秒，期间会有新记录；再增量读一次，数字才对应同一个时刻。
    report = run_app(app, data_dir, "usage")
    rows = [("首次索引耗时", f"{seconds:.1f} 秒", f"≤ {INDEX_LIMIT_SECONDS} 秒", seconds <= INDEX_LIMIT_SECONDS)]
    events, complete, _ = recount_as_read(data_dir, min(period["start"] for period in report["periods"].values()))
    rows.append(complete)
    for name, period in sorted(report["periods"].items()):
        inside = [entry for entry in events if period["start"] <= entry[0] < period["end"]]
        rows += compare_period(name, period, inside)
        used = {vendor_of(entry[1]) for entry in inside}
        rows.append((f"{name} 用过哪几家", *("、".join(sorted(names)) for names in (report["vendors"][name], used)),
                     report["vendors"][name].keys() == used))
        for vendor in VENDORS:
            if vendor in used and vendor in report["vendors"][name]:
                own = [entry for entry in inside if vendor_of(entry[1]) == vendor]
                rows += compare_period(f"{name} {vendor}", report["vendors"][name][vendor], own)
    return rows


def compare_period(name, period, inside):
    rows = [
        compare(f"{name} 请求数", period["requests"], len(inside)),
        compare(f"{name} 会话数", period["sessions"], len({entry[3] for entry in inside})),
    ]
    for index, key in enumerate(TOKEN_KEYS):
        rows.append(compare(f"{name} {key}", period["tokens"][key], sum(entry[4][index] for entry in inside)))
    costs = [cost_of(entry[1], entry[2], entry[4]) for entry in inside]
    rows.append(compare(f"{name} 价格未知的请求", period["unpricedRequests"], costs.count(None)))
    known = round(sum(cost for cost in costs if cost is not None), 2)
    rows.append(compare(f"{name} 等价费用（美元）", round(period["costUSD"], 2), known))
    return rows


def compare(name, actual, expected):
    difference = abs(actual - expected) / max(abs(expected), 1)
    return (name, f"{actual:,}", f"{expected:,}", difference <= TOLERANCE)


# ---------- 运行数量 ----------


def alive_since(pid):
    """返回进程启动时间；进程不存在时为 None。"""
    env = {**os.environ, "LC_ALL": "C", "TZ": "UTC"}
    text = subprocess.run(["ps", "-o", "lstart=", "-p", str(pid)], env=env, capture_output=True, text=True).stdout.strip()
    return calendar.timegm(time.strptime(text, "%a %b %d %H:%M:%S %Y")) if text else None


def count_running():
    sessions = agents = 0
    for path in (CLAUDE / "sessions").glob("*.json"):
        try:
            record = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        started = alive_since(record.get("pid", -1))
        if started is None or record.get("startedAt") is None:
            continue
        recorded = calendar.timegm(time.strptime(" ".join(record["procStart"].split()), "%a %b %d %H:%M:%S %Y"))
        if abs(started - recorded) > 5:
            continue
        sessions += 1
        for meta in (CLAUDE / "projects").glob(f"*/{record['sessionId']}/subagents/**/agent-*.meta.json"):
            transcript = Path(str(meta).replace(".meta.json", ".jsonl"))
            try:
                info, modified = json.loads(meta.read_text()), transcript.stat().st_mtime
            except (OSError, ValueError):
                continue
            finished = info.get("finished") or info.get("stoppedByUser")
            agents += 0 if finished or time.time() - modified > ACTIVE_SECONDS else 1
    return sessions, agents


def check_running(app, data_dir):
    """会话随时可能开始或结束，所以统计几次，有一次前后一致且与应用相同就算通过。"""
    for _ in range(RUNNING_ATTEMPTS):
        before, report, after = count_running(), run_app(app, data_dir, "running"), count_running()
        actual = (report["sessions"], report["subagents"])
        if before == after:
            break
    text = "{} 个会话，{} 个子 Agent".format
    return [("运行数量", text(*actual), text(*after), actual == after)]


# ---------- 额度 ----------


def read_claude():
    """直接问 claude 命令。各家都返回 {窗口: (已用百分比, 重置时间)}。"""
    command = shutil.which("claude") or str(Path.home() / ".local/bin/claude")
    arguments = [command, "-p", "/usage", "--safe-mode", "--output-format", "json", "--no-session-persistence"]
    result = subprocess.run(arguments, capture_output=True, text=True, timeout=QUOTA_SECONDS, stdin=subprocess.DEVNULL)
    text = json.loads(result.stdout)["result"]
    pattern = re.compile(
        r"^Current (session|week(?: \(([^)]+)\))?): (\d+(?:\.\d+)?)% used(?:.*?resets (.+))?$", re.MULTILINE)
    windows = {}
    for kind, scope, percent, reset in pattern.findall(text):
        identifier = kind.split(" ")[0]
        if scope and scope != "all models":
            identifier += ":" + scope.lower().split(" ")[0]
        windows[identifier] = (float(percent), parse_reset(reset))
    return windows


def parse_reset(text):
    """`Jan 2, 2027 at 5pm (Asia/Tokyo)` 或 `3:59pm (Asia/Tokyo)` → 时间戳；没有写年份或日期时，取之后最近的一次。"""
    match = re.match(r"(?:(\w{3}) (\d+)(?:, (\d{4}))?(?: at|,) )?(\d+)(?::(\d+))?(am|pm) \((.+)\)", text)
    if not match:
        return None
    month, day, year, hour, minute, half, zone = match.groups()
    now = datetime.now(ZoneInfo(zone))
    clock = dict(hour=int(hour) % 12 + (12 if half == "pm" else 0), minute=int(minute or 0), second=0, microsecond=0)
    if month is None:
        moment = now.replace(**clock)
        return (moment if moment > now else moment + timedelta(days=1)).timestamp()
    number = time.strptime(month, "%b").tm_mon
    moment = now.replace(year=int(year or now.year), month=number, day=int(day), **clock)
    return (moment if year or moment > now - timedelta(days=1) else moment.replace(year=now.year + 1)).timestamp()


def read_codex():
    """通过 codex app-server 的标准输入输出提问；只读额度，不发起对话。"""
    resources = "/Applications/ChatGPT.app/Contents/Resources"
    bundled = [path for path in (f"{resources}/codex-cli/bin/codex", f"{resources}/codex") if os.path.exists(path)]
    command = bundled[0] if bundled else shutil.which("codex") or "codex"
    requests = [
        {"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "verify", "version": "1"}}},
        {"method": "initialized"}, {"id": 2, "method": "account/rateLimits/read"},
    ]
    with subprocess.Popen([command, "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True) as process:
        timer = threading.Timer(QUOTA_SECONDS, process.kill)
        timer.start()
        process.stdin.write("".join(json.dumps(request) + "\n" for request in requests))
        process.stdin.flush()
        reply = next(message for message in map(json.loads, process.stdout) if message.get("id") == 2)
        timer.cancel()
        process.kill()
    limits, windows = reply["result"]["rateLimits"], {}
    for window in (limits.get("primary"), limits.get("secondary")):
        if window:
            minutes = window.get("windowDurationMins") or WINDOW_HOURS["week"] * 60
            period = next((name for name, hours in WINDOW_HOURS.items() if hours * 60 == minutes), f"{minutes:g}m")
            windows[f"gpt:{period}"] = (float(window["usedPercent"]), window.get("resetsAt"))
    return windows


def read_antigravity():
    command = shutil.which("agy") or str(Path.home() / ".local/bin/agy")
    result = subprocess.run(
        [command, "--log-file", "/dev/null", "usage", "--json"], capture_output=True, text=True, timeout=QUOTA_SECONDS,
        stdin=subprocess.DEVNULL)
    return parse_antigravity(json.loads(result.stdout))


def parse_antigravity(reply):
    """官方给的是剩余比例，换算成已用百分比。"""
    names = {"gemini-5h": "gemini:session", "gemini-weekly": "gemini:week",
             "3p-5h": "gemini-3p:session", "3p-weekly": "gemini-3p:week"}
    buckets = [bucket for group in reply["command"]["data"]["groups"] for bucket in group["buckets"]]
    resets = {bucket["id"]: bucket.get("reset_time") for bucket in buckets}
    return {
        names[bucket["id"]]: (
            (1 - bucket["remaining_fraction"]) * 100, parse_time(resets[bucket["id"]]) if resets[bucket["id"]] else None)
        for bucket in buckets if bucket["id"] in names and bucket.get("remaining_fraction") is not None
    }


def check_quota(app, data_dir):
    readers = {"claude": read_claude, "gpt": read_codex, "gemini": read_antigravity}
    with ThreadPoolExecutor(4) as pool:
        actual = pool.submit(run_app, app, data_dir, "quota")
        expected = {vendor: pool.submit(guarded_read, reader) for vendor, reader in readers.items()}
        report, windows = actual.result(), {vendor: job.result() for vendor, job in expected.items()}
    rows = []
    for vendor, expected in windows.items():
        if isinstance(expected, str) or report[vendor].get("error"):
            rows.append((f"{vendor} 额度", report[vendor].get("error") or "已读取", str(expected), False))
            continue
        values = {window["id"]: window for window in report[vendor]["windows"]}
        rows.append((f"{vendor} 额度窗口", *("、".join(sorted(names)) for names in (values, expected)),
                     values.keys() == expected.keys()))
        for key in sorted(expected):
            window, (percent, reset) = values.get(key, {}), expected[key]
            value = window.get("usedPercent", -100)
            rows.append((f"额度 {key}", f"{value:g}%", f"{percent:g}%", abs(value - percent) <= QUOTA_TOLERANCE))
            rows.append(compare_reset(key, window.get("resetsAt"), percent, reset))
    return rows


def compare_reset(key, shown, percent, reset):
    """没用过的窗口还没开始计时，官方给的总是「现在加上窗口长度」，应用应当不显示重置时间。"""
    length = window_hours(key) * HOUR
    if reset is None or (percent == 0 and abs(reset - time.time() - length) <= RESET_TOLERANCE * 2):
        return (f"重置时间 {key}", "没有" if shown is None else day_time(shown), "还没开始计时", shown is None)
    passed = shown is not None and abs(shown - reset) <= RESET_TOLERANCE
    return (f"重置时间 {key}", "没有" if shown is None else day_time(shown), day_time(reset), passed)


def day_time(value):
    return time.strftime("%m-%d %H:%M:%S", time.localtime(value))


def guarded_read(reader):
    """读取失败时返回原因，不影响其他几家。"""
    try:
        return reader()
    except Exception as error:
        return f"官方命令读取失败（{type(error).__name__}），没能核对"


# ---------- 重置前能不能用完 ----------


def check_pace(app, data_dir):
    """从原始记录重新计算速度；已用百分比和重置时间取自应用，由 check_quota 对照官方读数。"""
    report = run_app(app, data_dir, "pace")
    records, complete, readings = recount_as_read(data_dir, time.time() - HISTORY_DAYS * 24 * HOUR)
    events = [(entry[0], entry[1], cost_of(entry[1], entry[2], entry[4]), entry[3], entry[5]) for entry in records]
    windows = report["windows"]
    # 刚重置、用得太少又没有以往周期可参考时，测算不出来；用到 3% 以上就必须有。
    quotas = [window for quota in run_app(app, data_dir, "quota").values() for window in quota.get("windows", [])]
    needed = {window["id"] for window in quotas if MINIMUM_PERCENT <= window["usedPercent"] < 100} | {"week"}
    # Google 只给付费套餐 5 小时额度；只剩每周额度就是套餐没了，这时不该再测算。
    names = {window["id"] for window in quotas}
    lapsed = {"gemini:week"} & names if "gemini:session" not in names else set()
    missing = "、".join(sorted(needed - lapsed - windows.keys()))
    extra = "、".join(sorted(lapsed & windows.keys()))
    rows = [("该有却没有的「能否用完」测算", missing or "没有", "没有", not missing),
            ("套餐没了还在测算的额度", extra or "没有", "没有", not extra), complete]
    events = [event for event in events if event[2] is not None]
    for name, window in sorted(windows.items()):
        pace, now = window["pace"], window["pace"]["measuredAt"]
        pool, period, _ = split_window(name)
        own = [event for event in events if event[0] < now and covers(name, event[1])]
        unit, left = pace["costPerPercent"], (pace["resetsAt"] - now) / HOUR
        logged = readings if pool == "gpt" else []
        begin, end, percent = calibration(name, pace, report["readAt"][vendor_of_pool(pool)], logged)
        spent = sum(event[2] for event in own if begin <= event[0] < end)
        rows.append(close(f"{name} 每 1% 约合费用", unit, spent / percent if percent >= MINIMUM_PERCENT else 0))
        lookback = expected_lookback(name, left)
        minutes = [f"{seconds / 60:g} 分钟" for seconds in (pace["lookback"], lookback)]
        rows.append((f"{name} 速度看最近多久", *minutes, pace["lookback"] == lookback))
        current = sum(event[2] for event in own if event[0] >= now - lookback) / (lookback / HOUR) / unit
        needed = (100 - pace["usedPercent"]) / left
        rows.append(close(f"{name} 现在的速度", pace["currentPerHour"], current))
        rows.append(close(f"{name} 需要的速度", window["neededPerHour"], needed))
        fastest = fastest_stretch(own, now, max(1, round(left))) / unit
        record = pace.get("record", {}).get("percentPerHour", 0)
        rows.append(close(f"{name} 历史最快", record, fastest))
        limit = other_limit(name, windows)
        shown = pace.get("limit", {}).get("percent", math.inf)
        same = shown == limit or abs(shown - limit) <= PACE_TOLERANCE * limit
        rows.append((f"{name} 受其他窗口限制，最多再用", f"{shown:.4g}", f"{limit:.4g}", same))
        best = min(100, pace["usedPercent"] + min(max(record, current) * left, limit))
        remaining = 100 - pace["usedPercent"]
        projected = pace["usedPercent"] + (min(current * left, limit) if limit < remaining else current * left)
        forecast = window["forecast"]
        rows.append(close(f"{name} 重置时预计", window["projectedPercent"], projected))
        rows.append(close(f"{name} 重置时预计（额度卡片和走势图）", forecast["projectedPercentAtReset"], projected))
        if projected > ON_TIME[1]:
            end = now + remaining / current * HOUR
            rows.append(same_time(f"{name} 用完时间", window["exhaustsAt"], end))
            rows.append(same_time(f"{name} 用完时间（额度卡片和走势图）", forecast["exhaustsAt"], end))
        else:
            early = [name for name, source in (("测算", window), ("预测", forecast)) if source.get("exhaustsAt")]
            rows.append((f"{name} 重置前用不完", "、".join(early) or "没有给出用完时间", "没有给出用完时间", not early))
        expected = (
            "early" if projected > ON_TIME[1] else "onTime" if projected >= ON_TIME[0]
            else "hard" if best < ON_TIME[0] else "reachable")
        rows.append((f"{name} 结论", window["verdict"], expected, window["verdict"] == expected))
        for cycle in window["pastCycles"] if pool == "claude" else logged_cycles(period, pace, logged):
            if pool != "claude":
                rows.append(logged_cycle_row(name, cycle, window["pastCycles"]))
                continue
            end = cycle["resetsAt"]
            spent = sum(event[2] for event in own if end - 7 * 24 * HOUR <= event[0] < end)
            day = time.strftime("%m-%d", time.localtime(end))
            rows.append(close(f"{name} {day} 重置时用到", cycle["percent"], min(100, spent / unit)))
        if name in ("week", "gpt:week", "gemini:week"):
            costs = task_costs(own, now)
            for speed in pace["taskSpeeds"]:
                model = speed["model"]
                rows.append(close(f"单个任务 {model}", speed["percentPerHour"], costs.get(model, 0) / unit))
    return rows


def split_window(name):
    """`week:fable` → (claude, week, fable)；`gpt:week` → (gpt, week, "")。"""
    first, _, rest = name.partition(":")
    return ("claude", first, rest) if first in WINDOW_HOURS else (first, rest, "")


def vendor_of_pool(pool):
    return pool.partition("-")[0]


def window_hours(name):
    return WINDOW_HOURS[split_window(name)[1]]


def covers(name, model):
    """这个额度窗口统计不统计某个模型。"""
    pool, _, family = split_window(name)
    third_party = model.startswith(THIRD_PARTY)
    return vendor_of(model) == vendor_of_pool(pool) and third_party == (pool == "gemini-3p") and family in model


def cycles_in(period, readings):
    """把 Codex 记录里的读数按重置时间分成周期：{重置时间: [(时间, 百分比)]}。"""
    cycles = {}
    for at, minutes, percent, reset in sorted(readings):
        if minutes == WINDOW_HOURS[period] * 60:
            known = next((key for key in cycles if abs(key - reset) <= RESET_JITTER), reset)
            cycles.setdefault(known, []).append((at, percent))
    return cycles


def calibration(name, pace, read_at, readings):
    """折算依据：本周期用得够多就用本周期，否则用历史上用得最多的周期。返回 (开始, 结束, 百分比)。"""
    period, length = split_window(name)[1], window_hours(name) * HOUR
    current = (pace["resetsAt"] - length, read_at, min(100, pace["usedPercent"]))
    if current[2] >= RELIABLE_PERCENT:
        return current
    candidates = [current]
    for reset, points in cycles_in(period, readings).items():
        if abs(reset - pace["resetsAt"]) > RESET_JITTER:
            top = max(percent for _, percent in points)
            # 到顶以后不再增加，取第一次到顶；没到顶时取最后一次读数。
            at = next(at for at, percent in points if percent == top) if top >= 100 else points[-1][0]
            candidates.append((reset - length, at, min(100, top)))
    return max(candidates, key=lambda item: item[2])


def logged_cycles(period, pace, readings):
    """记录里已经结束的周期；这里只用重置时间和用到的最高百分比。"""
    oldest = pace["measuredAt"] - RECORD_DAYS * 24 * HOUR
    return [
        {"reset": reset, "percent": max(percent for _, percent in points)}
        for reset, points in cycles_in(period, readings).items()
        if abs(reset - pace["resetsAt"]) > RESET_JITTER and points[-1][0] >= oldest
    ]


def logged_cycle_row(name, cycle, shown):
    """官方可能提前重置，所以应用显示的结束时间不晚于记录里的重置时间。"""
    day = time.strftime("%m-%d", time.localtime(cycle["reset"]))
    latest = cycle["reset"] + RESET_JITTER
    found = [
        item["percent"] for item in shown if item["percent"] == cycle["percent"] and item["resetsAt"] <= latest]
    return (f"{name} 原定 {day} 重置的周期用到", f"{found[0]:g}%" if found else "没有", f"{cycle['percent']:g}%", bool(found))


def expected_lookback(name, hours_left):
    """README 写明的规则：5 小时窗口看 1 小时；每周额度越临近重置，看得越短。"""
    if split_window(name)[1] == "session":
        return HOUR
    return HOUR / 4 if hours_left <= 8 else 3 * HOUR if hours_left <= 24 else 24 * HOUR


def other_limit(name, windows):
    """同一份额度里统计全部模型的其他窗口，从现在到本窗口重置最多还能用多少，折算成本窗口的百分点。"""
    own, limits, pool = windows[name]["pace"], [], split_window(name)[0]
    for other, window in windows.items():
        if other == name or split_window(other)[0] != pool or split_window(other)[2]:
            continue
        pace = window["pace"]
        renewals = max(0, math.ceil((own["resetsAt"] - pace["resetsAt"]) / (window_hours(other) * HOUR)))
        dollars = (100 - pace["usedPercent"] + 100 * renewals) * pace["costPerPercent"]
        limits.append(dollars / own["costPerPercent"])
    return min(limits, default=math.inf)


def close(name, actual, expected):
    passed = abs(actual - expected) <= PACE_TOLERANCE * max(abs(expected), 0.01)
    return (name, f"{actual:.4g}", f"{expected:.4g}", passed)


def same_time(name, actual, expected):
    shown = [time.strftime("%H:%M:%S", time.localtime(value)) for value in (actual, expected)]
    return (name, *shown, abs(actual - expected) <= PACE_TOLERANCE * 2 * HOUR)


def fastest_stretch(events, now, hours):
    """最近 30 天里，连续 hours 个整点小时的最高平均费用。"""
    totals = {}
    for at, _, cost, _, _ in events:
        if at // HOUR * HOUR >= now - RECORD_DAYS * 24 * HOUR:
            totals[int(at // HOUR)] = totals.get(int(at // HOUR), 0) + cost
    if not totals:
        return 0
    return max(sum(totals.get(start + offset, 0) for offset in range(hours)) for start in totals) / hours


def task_costs(events, now):
    """每个模型：费用 ÷（每 10 分钟内活跃的任务数 × 10 分钟）。"""
    costs, active = {}, {}
    for at, model, cost, session, agent in events:
        if at >= now - TASK_DAYS * 24 * HOUR:
            costs[model] = costs.get(model, 0) + cost
            active.setdefault(model, set()).add((int(at // 600), session, agent))
    hours = {model: len(slots) / 6 for model, slots in active.items()}
    return {model: costs[model] / hours[model] for model in costs if hours[model] >= MINIMUM_TASK_HOURS}


# ---------- 隐私 ----------


def text_columns(database):
    columns = {}
    query = "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"
    for (table,) in database.execute(query):
        info = database.execute(f"PRAGMA table_info({table})").fetchall()
        columns[table] = [row[1] for row in info if row[2].upper() == "TEXT"]
    return columns


def check_privacy(app, data_dir):
    history = text_columns(sqlite3.connect(f"file:{data_dir / 'quota.sqlite'}?mode=ro", uri=True))
    database = sqlite3.connect(f"file:{data_dir / 'usage.sqlite'}?mode=ro", uri=True)
    columns = text_columns(database)
    columns.pop("meta", None)
    unexpected = set()
    for (state,) in database.execute("SELECT state FROM files WHERE state LIKE '{%'"):
        unexpected |= json.loads(state).keys() - STATE_KEYS
    longest = max(
        database.execute(f"SELECT COALESCE(MAX(LENGTH({column})), 0) FROM {table}").fetchone()[0]
        for table, names in columns.items() for column in names)
    sources = [path for folder in ("Sources", "Packages") for path in (ROOT / folder).rglob("*.swift") if ".build" not in path.parts]
    offenders = [path.name for path in sources if NETWORK_PATTERN.search(path.read_text())]
    secrets = [path.name for path in sources if SECRET_PATTERN.search(path.read_text())]
    symbols = subprocess.run(["nm", "-u", str(app)], capture_output=True, text=True).stdout
    linked = sorted(set(re.findall(r"_OBJC_CLASS_\$_NSURL(?:Session|Connection|Request)\w*|_nw_\w+", symbols)))
    return [
        ("数据库文字列", str(columns == TEXT_COLUMNS), "只有编号、模型、路径、标题", columns == TEXT_COLUMNS),
        ("额度历史的文字列", str(history == HISTORY_COLUMNS), "只有窗口编号和读数", history == HISTORY_COLUMNS),
        ("提到凭证文件的代码", "、".join(secrets) or "没有", "没有", not secrets),
        ("续读信息里的内容", "、".join(sorted(unexpected)) or "没有多余的", "没有多余的", not unexpected),
        ("最长的文字", f"{longest} 字", f"≤ {MAX_TEXT_LENGTH} 字", longest <= MAX_TEXT_LENGTH),
        ("网络代码", "、".join(offenders + linked) or "没有", "没有", not offenders and not linked),
    ]


def guarded(check, *arguments):
    """某一组核对中途出错时，只算这一组不通过，其余照常输出。"""
    try:
        return check(*arguments)
    except Exception as error:
        return [(check.__name__, f"{type(error).__name__}: {error}", "能正常核对", False)]


def main():
    app = Path(sys.argv[1]) if len(sys.argv) > 1 else next(filter(Path.exists, APPS), APPS[0])
    if not app.exists():
        sys.exit(f"找不到应用：{app}\n先运行 scripts/build-app.sh")
    began = time.time()
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        with ThreadPoolExecutor(3) as pool:
            jobs = [
                pool.submit(guarded, check, app, folder / name)
                for name, check in (("usage", check_usage), ("running", check_running), ("quota", check_quota))
            ]
            rows = [row for job in jobs for row in job.result()]
        rows += guarded(check_pace, app, folder / "usage")
        rows += guarded(check_privacy, app, folder / "usage")
    for name, actual, expected, passed in rows:
        print(f"{'通过' if passed else '不通过'}  {name}：应用 {actual}；核对 {expected}")
    failed = sum(1 for row in rows if not row[3])
    print(f"\n共 {len(rows)} 项，{failed} 项不通过，用时 {time.time() - began:.0f} 秒")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
