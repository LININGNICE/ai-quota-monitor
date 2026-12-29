import Darwin

/// 第一个无字面量的重复码从第二个历史偏移开始，第三个码表示最近偏移减一。
private struct RepeatOffsets {
    var first = 1
    var second = 4
    var third = 8

    @inline(__always)
    mutating func resolve(_ value: Int, literals: Int) -> Int {
        let distance: Int
        if value > 3 {
            distance = value - 3
        } else {
            switch value + (literals == 0 ? 1 : 0) {
            case 1:
                return first
            case 2:
                let previous = second
                second = first
                first = previous
                return previous
            case 3:
                distance = third
            default:
                distance = first - 1
            }
        }
        third = second
        second = first
        first = distance
        return distance
    }
}

struct Sequences {
    private static let threeByteCountBias = 0x7F00
    private static let minimumMatchLength = 3

    private var literalTable: FSETable?
    private var offsetTable: FSETable?
    private var matchTable: FSETable?
    private var repeats = RepeatOffsets()

    mutating func execute(input: inout ByteCursor, literals: ByteCursor, history: History) throws -> Int {
        var count = try input.byte()
        if count == 0 {
            guard input.count == 0 else { throw ZstdError.invalidFormat }
            (history.start + history.position).copyMemory(from: literals.pointer, byteCount: literals.count)
            return literals.count
        }
        if count == 255 {
            count = Self.threeByteCountBias + (try input.littleEndian(2))
        } else if count >= 128 {
            count = ((count - 128) << 8) + (try input.byte())
        }
        // 每条序列至少产生 3 个匹配字节，全部字面量最终都必须输出。
        guard count > 0, count * Self.minimumMatchLength + literals.count <= history.blockLimit else {
            throw ZstdError.invalidFormat
        }
        let modes = try input.byte()
        guard modes & 3 == 0 else { throw ZstdError.invalidFormat }
        let ll = try SequenceAlphabet.literals.table(modes >> 6, from: &input, previous: literalTable)
        let of = try SequenceAlphabet.offsets.table((modes >> 4) & 3, from: &input, previous: offsetTable)
        let ml = try SequenceAlphabet.matches.table((modes >> 2) & 3, from: &input, previous: matchTable)
        literalTable = ll
        offsetTable = of
        matchTable = ml
        var bits = try ReverseBits(input)
        var states = try SequenceStates(bits: &bits, ll: ll, of: of, ml: ml)
        return try Self.withEntries(ll, of, ml) { lengths, offsets, matches in
            let start = history.position
            let output = history.start + start
            let limit = history.blockLimit
            var used = 0
            var written = 0
            for index in 0..<count {
                let sequence = try states.decode(
                    &bits, lengths: lengths, offsets: offsets, matches: matches, last: index + 1 == count)
                let length = sequence.literals
                let match = sequence.match
                guard length <= literals.count - used, length + match <= limit - written else {
                    throw ZstdError.invalidFormat
                }
                if length > 0 {
                    memcpy(output + written, literals.pointer + used, length)
                    used += length
                    written += length
                }
                let distance = repeats.resolve(sequence.offset, literals: length)
                try history.copyMatch(at: start + written, distance: distance, length: match)
                written += match
            }
            let tail = literals.count - used
            guard bits.remaining == 0, tail <= limit - written else { throw ZstdError.invalidFormat }
            memcpy(output + written, literals.pointer + used, tail)
            return written + tail
        }
    }

    /// 三张表的指针只在本次块解码期间借用，不跨越表的更新。
    private static func withEntries(
        _ ll: FSETable, _ of: FSETable, _ ml: FSETable,
        _ body: (UnsafePointer<FSEEntry>, UnsafePointer<FSEEntry>, UnsafePointer<FSEEntry>) throws -> Int
    ) throws -> Int {
        return try ll.entries.withUnsafeBufferPointer { literalEntries in
            try of.entries.withUnsafeBufferPointer { offsetEntries in
                try ml.entries.withUnsafeBufferPointer { matchEntries in
                    guard let lengths = literalEntries.baseAddress, let offsets = offsetEntries.baseAddress,
                        let matches = matchEntries.baseAddress
                    else { throw ZstdError.invalidFormat }
                    return try body(lengths, offsets, matches)
                }
            }
        }
    }
}
