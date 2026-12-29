/// FSE 概率表按字节从前往后读，低位优先。每个字段最多 10 位。
struct ForwardBits {
    let bytes: ByteCursor
    private(set) var position = 0

    mutating func read(_ width: Int) throws -> Int {
        guard position + width <= bytes.count * 8 else { throw ZstdError.invalidFormat }
        let offset = position >> 3
        let shift = position & 7
        position += width
        var value = Int(bytes.pointer.load(fromByteOffset: offset, as: UInt8.self))
        if shift + width > 8 {
            value |= Int(bytes.pointer.load(fromByteOffset: offset + 1, as: UInt8.self)) << 8
        }
        if shift + width > 16 {
            value |= Int(bytes.pointer.load(fromByteOffset: offset + 2, as: UInt8.self)) << 16
        }
        return (value >> shift) & ((1 << width) - 1)
    }
}

/// Huffman 和 FSE 数据从最后一个置位标记往回读。短尾部另存为零填充的字，
/// 快路径只在流内取完整的 8 字节，任何长度的输入都不需要额外的可读空间。
struct ReverseBits {
    private let start: UnsafeRawPointer
    private let prefix: UInt64
    private(set) var remaining: Int

    init(_ bytes: ByteCursor) throws {
        guard bytes.count > 0 else { throw ZstdError.invalidFormat }
        start = bytes.pointer
        let marker = start.load(fromByteOffset: bytes.count - 1, as: UInt8.self)
        guard marker != 0 else { throw ZstdError.invalidFormat }
        remaining = bytes.count * 8 - 1 - marker.leadingZeroBitCount
        var first: UInt64 = 0
        if bytes.count >= 8 {
            first = UInt64(littleEndian: start.loadUnaligned(as: UInt64.self))
        } else {
            for index in 0..<bytes.count {
                first |= UInt64(start.load(fromByteOffset: index, as: UInt8.self)) << (8 * index)
            }
        }
        prefix = first
    }

    /// 返回高位对齐的预读结果，一次至少能查看 57 位（流末端补零）。
    @inline(__always)
    func lookahead() -> UInt64 {
        if remaining <= 56 {
            return remaining == 0 ? 0 : prefix &<< (64 - remaining)
        }
        let offset = ((remaining + 7) >> 3) - 8
        let word = start.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
        return UInt64(littleEndian: word) &<< ((-remaining) & 7)
    }

    @inline(__always)
    mutating func consume(_ width: Int) throws {
        guard width <= remaining else { throw ZstdError.invalidFormat }
        remaining -= width
    }

    @inline(__always)
    mutating func read(_ width: Int) throws -> Int {
        let word = lookahead()
        try consume(width)
        return Self.high(word, width)
    }

    /// 拆成两次移位以涵盖宽度为零的字段。调用方的字段宽度至多为 31。
    @inline(__always)
    static func high(_ word: UInt64, _ width: Int) -> Int {
        Int((word &>> 1) &>> (63 - width))
    }
}
