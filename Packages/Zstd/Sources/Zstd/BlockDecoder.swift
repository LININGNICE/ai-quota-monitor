import Darwin

/// 一帧共享字面量暂存区、最近的 Huffman 树、三张 FSE 表和重复偏移历史。
final class BlockDecoder {
    private enum LiteralType: Int {
        case raw, runLength, compressed, treeless
    }

    private let scratch = UnsafeMutableRawPointer.allocate(byteCount: FrameHeader.maxBlock, alignment: 16)
    private var tree: Huffman?
    private var sequences = Sequences()

    deinit { scratch.deallocate() }

    func decode(_ input: inout ByteCursor, history: History) throws -> Int {
        let literals = try readLiterals(&input, limit: history.blockLimit)
        return try sequences.execute(input: &input, literals: literals, history: history)
    }

    private func readLiterals(_ input: inout ByteCursor, limit: Int) throws -> ByteCursor {
        let header = try input.byte()
        guard let kind = LiteralType(rawValue: header & 3) else { throw ZstdError.invalidFormat }
        let format = (header >> 2) & 3
        if kind == .raw || kind == .runLength {
            let count: Int
            if format & 1 == 0 {
                count = header >> 3
            } else {
                let extra = try input.littleEndian(format == 1 ? 1 : 2)
                count = (header >> 4) | (extra << 4)
            }
            guard count <= limit else { throw ZstdError.invalidFormat }
            if kind == .raw { return try input.take(count) }
            let byte = try input.byte()
            memset(scratch, Int32(byte), count)
            return ByteCursor(pointer: scratch, count: count)
        }

        // 压缩字面量的两个长度字段等宽，依格式分别占 10、10、14、18 位。
        let extraBytes = max(2, format + 1)
        let width = extraBytes * 4 + 2
        let fields = (header >> 4) | (try input.littleEndian(extraBytes) << 4)
        let count = fields & ((1 << width) - 1)
        guard count <= limit else { throw ZstdError.invalidFormat }
        var packed = try input.take(fields >> width)
        if kind == .compressed { tree = try Huffman(&packed) }
        guard let tree else { throw ZstdError.invalidFormat }
        try tree.decode(packed, fourStreams: format != 0, into: scratch, count: count)
        return ByteCursor(pointer: scratch, count: count)
    }
}
