/// 初始状态和状态转移都由表的精度约束。构表时已检查每个转移的整个取值区间。
struct SequenceStates {
    private var literal: Int
    private var offset: Int
    private var match: Int

    init(bits: inout ReverseBits, ll: FSETable, of: FSETable, ml: FSETable) throws {
        literal = try bits.read(ll.log)
        offset = try bits.read(of.log)
        match = try bits.read(ml.log)
    }

    /// 每条序列分两次预读。第一组是偏移和匹配长度的附加位，至多 31 + 16 位。
    /// 第二组是字面量附加位和三次状态转移，至多 16 + 9 + 9 + 8 位。
    @inline(__always)
    mutating func decode(
        _ bits: inout ReverseBits, lengths: UnsafePointer<FSEEntry>, offsets: UnsafePointer<FSEEntry>,
        matches: UnsafePointer<FSEEntry>, last: Bool
    ) throws -> (literals: Int, offset: Int, match: Int) {
        let ll = lengths[literal]
        let of = offsets[offset]
        let ml = matches[match]
        let offsetWidth = Int(of.extraBits)
        let matchWidth = Int(ml.extraBits)
        let literalWidth = Int(ll.extraBits)
        let first = bits.lookahead()
        try bits.consume(offsetWidth + matchWidth)
        let value = Int(of.base) + ReverseBits.high(first, offsetWidth)
        let length = Int(ml.base) + ReverseBits.high(first &<< offsetWidth, matchWidth)

        let second = bits.lookahead()
        let count = Int(ll.base) + ReverseBits.high(second, literalWidth)
        if last {
            try bits.consume(literalWidth)
        } else {
            let matchStart = literalWidth + Int(ll.stateBits)
            let offsetStart = matchStart + Int(ml.stateBits)
            try bits.consume(offsetStart + Int(of.stateBits))
            literal = Int(ll.next) + ReverseBits.high(second &<< literalWidth, Int(ll.stateBits))
            match = Int(ml.next) + ReverseBits.high(second &<< matchStart, Int(ml.stateBits))
            offset = Int(of.next) + ReverseBits.high(second &<< offsetStart, Int(of.stateBits))
        }
        return (count, value, length)
    }
}
