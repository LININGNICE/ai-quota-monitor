/// Huffman 表按权重从低到高排列，同一权重内按字节值排列。
struct Huffman {
    struct Entry {
        let symbol: UInt8
        let length: UInt8
    }

    private static let maxDepth = 11
    private static let maxExplicit = 255
    let depth: Int
    let entries: [Entry]

    init(_ input: inout ByteCursor) throws {
        var weights = try Self.weights(&input)
        var total = 0
        var ranks = [Int](repeating: 0, count: Self.maxDepth + 1)
        for weight in weights where weight != 0 {
            guard weight <= Self.maxDepth else { throw ZstdError.invalidFormat }
            ranks[weight] += 1
            total += 1 << (weight - 1)
        }
        let depth = Int.bitWidth - total.leadingZeroBitCount
        guard depth > 0, depth <= Self.maxDepth else { throw ZstdError.invalidFormat }
        let size = 1 << depth
        let missing = size - total
        guard missing.nonzeroBitCount == 1 else { throw ZstdError.invalidFormat }
        let last = missing.trailingZeroBitCount + 1
        weights.append(last)
        ranks[last] += 1
        guard ranks[1] >= 2, ranks[1].isMultiple(of: 2) else { throw ZstdError.invalidFormat }

        // 将每组的符号个数换成该组在查找表中的起点。
        var offset = 0
        for weight in 1...depth {
            let count = ranks[weight]
            ranks[weight] = offset
            offset += count << (weight - 1)
        }
        guard offset == size else { throw ZstdError.invalidFormat }
        var entries = [Entry](repeating: Entry(symbol: 0, length: 0), count: size)
        for (symbol, weight) in weights.enumerated() where weight != 0 {
            let item = Entry(symbol: UInt8(symbol), length: UInt8(depth + 1 - weight))
            let start = ranks[weight]
            let end = start + (1 << (weight - 1))
            for index in start..<end { entries[index] = item }
            ranks[weight] = end
        }
        self.entries = entries
        self.depth = depth
    }

    private static func weights(_ input: inout ByteCursor) throws -> [Int] {
        let header = try input.byte()
        var weights = [Int]()
        weights.reserveCapacity(maxExplicit + 1)
        if header >= 128 {
            let count = header - 127
            while weights.count < count {
                let pair = try input.byte()
                weights.append(pair >> 4)
                if weights.count < count { weights.append(pair & 15) }
            }
        } else {
            var packed = try input.take(header)
            let table = try FSETable.read(&packed, maxLog: 6, codes: SymbolCode.weights)
            var stream = try ReverseBits(packed)
            var current = try stream.read(table.log)
            var other = try stream.read(table.log)
            // 两个 FSE 状态交替前进。第一次无法完成转移时，另一状态还要输出最后一个权重。
            while true {
                guard weights.count + 2 <= maxExplicit else { throw ZstdError.invalidFormat }
                let entry = table.entries[current]
                weights.append(Int(entry.base))
                let width = Int(entry.stateBits)
                if width > stream.remaining {
                    weights.append(Int(table.entries[other].base))
                    break
                }
                let next = Int(entry.next) + (try stream.read(width))
                current = other
                other = next
            }
        }
        return weights
    }
}
