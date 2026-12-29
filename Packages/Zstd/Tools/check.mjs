// 在 Packages/Zstd 下执行 swift build -c release --disable-sandbox --product ZstdCheck
// ~/.local/node/bin/node Tools/check.mjs [--benchmark-only] [--limit N] [目录或 .zst 文件 ...]
import { execFile } from 'node:child_process';
import { createHash } from 'node:crypto';
import { lstatSync, readdirSync, readFileSync } from 'node:fs';
import { availableParallelism, homedir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Worker, isMainThread, parentPort, workerData } from 'node:worker_threads';
import { zstdDecompressSync } from 'node:zlib';

const binary = fileURLToPath(new URL('../.build/release/ZstdCheck', import.meta.url));

function swift(mode, files) {
    return new Promise((accept, reject) => {
        const child = execFile(binary, [mode], { maxBuffer: 16 << 20 }, (error, stdout) => {
            if (error) return reject(error);
            try {
                accept(JSON.parse(stdout));
            } catch (e) {
                reject(e);
            }
        });
        child.stdin.on('error', reject);
        child.stdin.end(JSON.stringify(files));
    });
}

function reference(path) {
    try {
        const data = zstdDecompressSync(readFileSync(path));
        return { bytes: data.length, sha256: createHash('sha256').update(data).digest('hex') };
    } catch {
        return null;
    }
}

async function compare(files) {
    // 每个工作线程对应一个顺序解码的 Swift 进程，按相同顺序计算摘要。
    const pending = swift('check', files);
    const expected = files.map(reference);
    const actual = await pending;
    if (actual.length !== files.length) throw new Error();
    const counts = { matched: 0, mismatched: 0, errors: 0 };
    for (const [i, node] of expected.entries()) {
        const swift = actual[i];
        if (!node || !swift) counts.errors++;
        else if (node.bytes !== swift.bytes || node.sha256 !== swift.sha256) counts.mismatched++;
        else {
            counts.matched++;
            continue;
        }
        console.error(JSON.stringify({ file: basename(files[i]), node, swift }));
    }
    return counts;
}

function runWorker(files) {
    return new Promise((accept, reject) => {
        const worker = new Worker(new URL(import.meta.url), { workerData: files });
        let counts;
        worker.once('message', value => { counts = value; });
        worker.once('error', reject);
        worker.once('exit', code => code || !counts ? reject(new Error()) : accept(counts));
    });
}

function collect(path, files) {
    const stat = lstatSync(path);
    if (stat.isDirectory()) {
        for (const entry of readdirSync(path)) collect(join(path, entry), files);
    } else if (stat.isFile() && path.endsWith('.zst')) {
        files.add(path);
    }
}

async function main() {
    const roots = [];
    let limit = Infinity;
    let benchmarkOnly = false;
    const args = process.argv.slice(2);
    for (let i = 0; i < args.length; i++) {
        if (args[i] === '--limit') {
            limit = Number(args[++i]);
            if (!Number.isSafeInteger(limit) || limit <= 0) throw new Error();
        } else if (args[i] === '--benchmark-only') benchmarkOnly = true;
        else if (args[i].startsWith('-')) throw new Error();
        else roots.push(resolve(args[i]));
    }
    if (!roots.length) {
        for (const dir of ['sessions', 'archived_sessions']) roots.push(join(homedir(), '.codex', dir));
    }

    const paths = new Set();
    for (const root of roots) collect(root, paths);
    const files = [...paths].sort().slice(0, limit);
    if (!files.length) throw new Error();

    if (!benchmarkOnly) {
        const start = performance.now();
        const concurrency = Math.min(6, availableParallelism(), files.length);
        const batches = Array.from({ length: concurrency }, () => []);
        files.forEach((path, i) => batches[i % concurrency].push(path));
        const totals = { matched: 0, mismatched: 0, errors: 0 };
        for (const result of await Promise.all(batches.map(runWorker))) {
            for (const key of Object.keys(totals)) totals[key] += result[key];
        }
        console.log(JSON.stringify({ files: files.length, ...totals, seconds: (performance.now() - start) / 1000 }));
        if (totals.matched !== files.length) process.exitCode = 1;
    }

    // 等比对进程全部退出后，再用单个 Swift 进程测速。计入文件读取，不计入哈希和进程启动。
    const { bytes, seconds, failures } = await swift('benchmark', files);
    for (const i of failures) console.error(JSON.stringify({ failed: basename(files[i]) }));
    console.log(JSON.stringify({
        files: files.length, errors: failures.length, bytes, seconds,
        singleThreadMBps: Number((bytes / seconds / 1e6).toFixed(2)),
    }));
    if (failures.length) process.exitCode = 1;
}

if (isMainThread) {
    main().catch(() => {
        console.error('校验未完成，请检查参数、输入路径和 release 构建。');
        process.exitCode = 1;
    });
} else {
    parentPort.postMessage(await compare(workerData));
}
