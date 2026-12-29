/// 表项同时携带符号的长度/偏移解码信息，序列循环只需查一次表。
struct FSEEntry {
    let base: UInt32
    let next: UInt16
    let extraBits: UInt8
    let stateBits: UInt8

    init(_ code: SymbolCode, next: Int = 0, width: Int = 0) {
        base = UInt32(code.base)
        extraBits = UInt8(code.bits)
        self.next = UInt16(next)
        stateBits = UInt8(width)
    }
}

/// RFC 8878 §4.1。读入规范化频数后，将每个状态映射到符号和下一状态的范围。
struct FSETable {
    let log: Int
    let entries: [FSEEntry]

    static func read(_ input: inout ByteCursor, maxLog: Int, codes: [SymbolCode]) throws -> Self {
        var bits = ForwardBits(bytes: input)
        let log = try bits.read(4) + 5
        guard log <= maxLog else { throw ZstdError.invalidFormat }
        var remaining = 1 << log
        var counts = [Int]()
        counts.reserveCapacity(codes.count)
        while remaining > 0 {
            guard counts.count < codes.count else { throw ZstdError.invalidFormat }
            // 取值区间为 0...remaining+1，靠前的值可以少用一位。
            let width = Int.bitWidth - 1 - (remaining + 1).leadingZeroBitCount
            let cutoff = (2 << width) - remaining - 2
            var value = try bits.read(width)
            if value >= cutoff, try bits.read(1) != 0 {
                value += (1 << width) - cutoff
            }
            let count = value - 1
            guard abs(count) <= remaining else { throw ZstdError.invalidFormat }
            counts.append(count)
            remaining -= abs(count)
            if count == 0 {
                var run: Int
                repeat {
                    run = try bits.read(2)
                    guard counts.count + run < codes.count else { throw ZstdError.invalidFormat }
                    counts.append(contentsOf: repeatElement(0, count: run))
                } while run == 3
            }
        }
        _ = try input.take((bits.position + 7) >> 3)
        return try build(log: log, counts: counts, codes: codes)
    }

    static func build(log: Int, counts: [Int], codes: [SymbolCode]) throws -> Self {
        let size = 1 << log
        guard counts.count <= codes.count, counts.reduce(0, { $0 + abs($1) }) == size,
            counts.filter({ $0 != 0 }).count > 1
        else { throw ZstdError.invalidFormat }

        var symbols = [Int](repeating: 0, count: size)
        var next = counts
        var end = size
        for (symbol, count) in counts.enumerated() where count == -1 {
            end -= 1
            symbols[end] = symbol
            next[symbol] = 1
        }

        // 步长为奇数，对 2 的幂取模必能遍历全表。跳过已经留给 -1 的尾部。
        let step = (size >> 1) + (size >> 3) + 3
        var position = 0
        for (symbol, count) in counts.enumerated() where count > 0 {
            for _ in 0..<count {
                symbols[position] = symbol
                repeat {
                    position = (position + step) & (size - 1)
                } while position >= end
            }
        }
        guard position == 0 else { throw ZstdError.invalidFormat }

        var entries = [FSEEntry]()
        entries.reserveCapacity(size)
        for symbol in symbols {
            let state = next[symbol]
            next[symbol] += 1
            let width = log - (Int.bitWidth - 1 - state.leadingZeroBitCount)
            let base = (state << width) - size
            guard width >= 0, base >= 0, base + (1 << width) <= size else { throw ZstdError.invalidFormat }
            entries.append(FSEEntry(codes[symbol], next: base, width: width))
        }
        return Self(log: log, entries: entries)
    }
}
