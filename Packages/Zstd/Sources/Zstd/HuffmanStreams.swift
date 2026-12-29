extension Huffman {
    /// 一次移入至多 5 个符号，最多用 55 位。每批结束时统一检查实际消耗的位数。
    private struct Batch {
        var word: UInt64
        var used = 0

        @inline(__always)
        mutating func decode(_ table: UnsafePointer<Entry>, _ shift: Int) -> UInt8 {
            let item = table[Int(word &>> shift)]
            let bits = Int(item.length)
            word &<<= bits
            used += bits
            return item.symbol
        }
    }

    func decode(_ bytes: ByteCursor, fourStreams: Bool, into output: UnsafeMutableRawPointer, count: Int) throws {
        try entries.withUnsafeBufferPointer { buffer in
            guard let table = buffer.baseAddress else { throw ZstdError.invalidFormat }
            let shift = UInt64.bitWidth - depth
            if !fourStreams {
                var bits = try ReverseBits(bytes)
                try finish(&bits, table, shift, output, count)
                return
            }

            let stride = (count + 3) / 4
            let last = count - 3 * stride
            guard stride > 0, last >= 0 else { throw ZstdError.invalidFormat }
            var data = bytes
            let firstSize = try data.littleEndian(2)
            let secondSize = try data.littleEndian(2)
            let thirdSize = try data.littleEndian(2)
            var a = try ReverseBits(data.take(firstSize))
            var b = try ReverseBits(data.take(secondSize))
            var c = try ReverseBits(data.take(thirdSize))
            var d = try ReverseBits(data)

            // 四条独立依赖链交错执行。表长为 2^depth，任意 depth 位索引都有效。
            var index = 0
            let batchSize = 5
            while index + batchSize <= last {
                var first = Batch(word: a.lookahead())
                var second = Batch(word: b.lookahead())
                var third = Batch(word: c.lookahead())
                var fourth = Batch(word: d.lookahead())
                for _ in 0..<batchSize {
                    output.storeBytes(of: first.decode(table, shift), toByteOffset: index, as: UInt8.self)
                    output.storeBytes(of: second.decode(table, shift), toByteOffset: index + stride, as: UInt8.self)
                    output.storeBytes(of: third.decode(table, shift), toByteOffset: index + 2 * stride, as: UInt8.self)
                    output.storeBytes(of: fourth.decode(table, shift), toByteOffset: index + 3 * stride, as: UInt8.self)
                    index += 1
                }
                try a.consume(first.used)
                try b.consume(second.used)
                try c.consume(third.used)
                try d.consume(fourth.used)
            }
            try finish(&a, table, shift, output + index, stride - index)
            try finish(&b, table, shift, output + stride + index, stride - index)
            try finish(&c, table, shift, output + 2 * stride + index, stride - index)
            try finish(&d, table, shift, output + 3 * stride + index, last - index)
        }
    }

    private func finish(
        _ stream: inout ReverseBits, _ table: UnsafePointer<Entry>, _ shift: Int,
        _ output: UnsafeMutableRawPointer, _ count: Int
    ) throws {
        for index in 0..<count {
            var batch = Batch(word: stream.lookahead())
            output.storeBytes(of: batch.decode(table, shift), toByteOffset: index, as: UInt8.self)
            try stream.consume(batch.used)
        }
        guard stream.remaining == 0 else { throw ZstdError.invalidFormat }
    }
}
