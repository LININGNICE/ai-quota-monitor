import Contracts
import Foundation

/// 从记录文件末尾查找当前模型，按文件缓存结果。
struct TranscriptModelReader {
    private struct Entry {
        let stamp: FileStamp
        /// 已扫描到的最后一个完整行之后的位置。
        let scannedEnd: Int
        let model: String?
    }

    private static let firstChunk = 256 * 1024
    private static let maxChunk = 8 * 1024 * 1024
    private static let markers = [Data(#""type":"assistant""#.utf8), Data(#""type":"api-request""#.utf8)]

    private var cache: [String: Entry] = [:]

    /// 返回规范化的模型编号；还没有请求时为 nil。
    mutating func model(at url: URL, stamp: FileStamp) -> String? {
        let previous = cache[url.path]
        if let previous, previous.stamp == stamp {
            return previous.model
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return previous?.model
        }
        defer { try? handle.close() }
        // 只扫描新增部分；文件变短说明被改写，从头处理。
        let grown = previous.map { stamp.size >= $0.stamp.size } ?? false
        let floor = grown ? previous?.scannedEnd ?? 0 : 0
        let result = scan(handle, size: stamp.size, floor: floor)
        let model = result.model ?? (grown ? previous?.model : nil)
        cache[url.path] = Entry(stamp: stamp, scannedEnd: result.end ?? floor, model: model)
        return model
    }

    /// 从末尾分块向前找，不早于 `floor`；`floor` 总是行首。
    private func scan(_ handle: FileHandle, size: Int, floor: Int) -> (model: String?, end: Int?) {
        var chunk = Self.firstChunk
        while true {
            let start = max(floor, size - chunk)
            guard (try? handle.seek(toOffset: UInt64(start))) != nil,
                let data = try? handle.read(upToCount: size - start)
            else {
                return (nil, nil)
            }
            let end = data.lastIndex(of: JSONByte.newline).map {
                start + data.distance(from: data.startIndex, to: $0) + 1
            }
            let model = lastModel(in: data, skipsFirstLine: start > floor)
            if model != nil || start == floor || chunk >= Self.maxChunk {
                return (model, end)
            }
            chunk *= 2
        }
    }

    /// 只定位含标记的行，避免把整块逐行切开。
    private func lastModel(in data: Data, skipsFirstLine: Bool) -> String? {
        let newline = Data([JSONByte.newline])
        var lower = data.startIndex
        if skipsFirstLine {
            lower = data.range(of: newline)?.upperBound ?? data.endIndex
        }
        var upper = data.endIndex
        while let hit = lastMarker(in: data, range: lower..<upper) {
            let start = data.range(of: newline, options: .backwards, in: lower..<hit)?.upperBound ?? lower
            let end = data.range(of: newline, in: hit..<data.endIndex)?.lowerBound ?? data.endIndex
            if let model = model(inLine: data[start..<end]) {
                return model
            }
            upper = start
        }
        return nil
    }

    private func lastMarker(in data: Data, range: Range<Data.Index>) -> Data.Index? {
        Self.markers.compactMap { data.range(of: $0, options: .backwards, in: range)?.lowerBound }.max()
    }

    private func model(inLine line: Data) -> String? {
        guard let json = JSONFile.object(from: Data(line)) else {
            return nil
        }
        let container: String
        switch json["type"] as? String {
        case "assistant": container = "message"
        case "api-request": container = "params"
        default: return nil
        }
        guard let model = (json[container] as? [String: Any])?["model"] as? String, model != ModelID.synthetic else {
            return nil
        }
        return ModelID.canonical(model)
    }
}
