import Darwin

/// 环形窗口多预留一块，使每个块的输出都连续。环尾随实际块边界移动，避免搬移整个窗口。
final class History {
    let window: Int
    let blockLimit: Int
    let start: UnsafeMutableRawPointer
    var position = 0
    private(set) var previousEnd = 0

    init(window: Int, blockLimit: Int) {
        self.window = window
        self.blockLimit = blockLimit
        start = .allocate(byteCount: max(1, window + blockLimit), alignment: 16)
    }

    deinit { start.deallocate() }

    func beginBlock() {
        if position > window {
            previousEnd = position
            position = 0
        }
    }

    /// 调用方已检查本次写入不超过块末尾。首次绕回前不能引用帧起点之前的数据。
    @inline(__always)
    func copyMatch(at index: Int, distance: Int, length: Int) throws {
        guard distance > 0, distance <= window else { throw ZstdError.invalidFormat }
        var destination = start + index
        var remaining = length
        if distance > index {
            let beforeStart = distance - index
            guard beforeStart <= previousEnd else { throw ZstdError.invalidFormat }
            let count = min(beforeStart, remaining)
            memmove(destination, start + (previousEnd - beforeStart), count)
            remaining -= count
            if remaining == 0 { return }
            destination += count
        }

        let source = destination - distance
        if remaining <= distance {
            memcpy(destination, source, remaining)
        } else if distance == 1 {
            memset(destination, Int32(source.load(as: UInt8.self)), remaining)
        } else {
            // 重叠匹配需要使用刚写入的字节。每次复制的长度至多为已生成的前缀长度。
            var available = distance
            while remaining > 0 {
                let count = min(available, remaining)
                memcpy(destination, source, count)
                destination += count
                remaining -= count
                available += count
            }
        }
    }
}
