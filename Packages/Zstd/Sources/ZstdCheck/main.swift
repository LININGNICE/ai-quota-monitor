import CryptoKit
import Foundation
import Zstd

// 由 Tools/check.mjs 分配文件。仅在进程间传递路径、长度和摘要。
private struct ResultRow: Encodable {
    let bytes: Int
    let sha256: String
}

private func check(_ path: String) throws -> ResultRow {
    var bytes = 0
    var hash = SHA256()
    try Zstd.decompress(fileAt: path) { chunk in
        bytes += chunk.count
        hash.update(bufferPointer: chunk)
    }
    let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
    return ResultRow(bytes: bytes, sha256: digest)
}

private struct Benchmark: Encodable {
    let bytes: Int
    let seconds: Double
    let failures: [Int]
}

private func benchmark(_ paths: [String]) -> Benchmark {
    var bytes = 0
    var failures: [Int] = []
    let start = DispatchTime.now().uptimeNanoseconds
    for (index, path) in paths.enumerated() {
        autoreleasepool {
            var count = 0
            do {
                try Zstd.decompress(fileAt: path) { count += $0.count }
                bytes += count
            } catch {
                failures.append(index)
            }
        }
    }
    let elapsed = DispatchTime.now().uptimeNanoseconds - start
    return Benchmark(bytes: bytes, seconds: Double(elapsed) / 1e9, failures: failures)
}

do {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    let paths = try JSONDecoder().decode([String].self, from: input)
    let output: Data
    switch CommandLine.arguments.dropFirst().first {
    case "check":
        // 与输入逐项对应，解压失败用 null 表示，不输出原始错误或解压内容。
        let rows = paths.map { path in autoreleasepool { try? check(path) } }
        output = try JSONEncoder().encode(rows)
    case "benchmark":
        output = try JSONEncoder().encode(benchmark(paths))
    default:
        exit(2)
    }
    FileHandle.standardOutput.write(output)
} catch {
    exit(1)
}
