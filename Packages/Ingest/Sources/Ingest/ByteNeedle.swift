import Darwin

/// 在原始字节里查找固定串；用 `memchr` 定位锚点字符，调试构建下也足够快。
struct ByteNeedle: Sendable {
    private let bytes: [UInt8]
    private let anchorOffset: Int

    /// `anchor` 应选记录里相对少见的字符。
    init(_ text: String, anchor: Character = "{") {
        bytes = Array(text.utf8)
        anchorOffset = anchor.asciiValue.flatMap { Array(text.utf8).firstIndex(of: $0) } ?? 0
    }

    /// 是否以该串开头。
    func isPrefix(of buffer: UnsafeRawBufferPointer) -> Bool {
        guard let base = buffer.baseAddress, buffer.count >= bytes.count else { return false }
        return memcmp(base, bytes, bytes.count) == 0
    }

    /// 是否在任意位置出现。
    func occurs(in buffer: UnsafeRawBufferPointer) -> Bool {
        guard let base = buffer.baseAddress, buffer.count >= bytes.count else { return false }
        let anchor = Int32(bytes[anchorOffset])
        var cursor = base + anchorOffset
        let end = base + (buffer.count - bytes.count + anchorOffset + 1)
        while cursor < end, let hit = memchr(cursor, anchor, cursor.distance(to: end)) {
            let found = UnsafeRawPointer(hit)
            if memcmp(found - anchorOffset, bytes, bytes.count) == 0 { return true }
            cursor = found + 1
        }
        return false
    }
}
