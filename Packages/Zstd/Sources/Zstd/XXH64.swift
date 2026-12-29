/// Zstandard 帧校验使用种子为零的 XXH64，取结果的低 32 位。
struct XXH64 {
    private static let p1: UInt64 = 11_400_714_785_074_694_791
    private static let p2: UInt64 = 14_029_467_366_897_019_727
    private static let p3: UInt64 = 1_609_587_929_392_839_161
    private static let p4: UInt64 = 9_650_029_242_287_828_579
    private static let p5: UInt64 = 2_870_177_450_012_600_261

    private var a = p1 &+ p2
    private var b = p2
    private var c: UInt64 = 0
    private var d = 0 &- p1
    private var length: UInt64 = 0
    // 未满 32 字节的尾部直接存入结构体，避免为小块分配堆内存。
    private var tail: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)

    init() {}

    @inline(__always)
    private static func rotate(_ value: UInt64, _ bits: Int) -> UInt64 {
        (value &<< bits) | (value &>> (64 - bits))
    }

    @inline(__always)
    private static func round(_ state: UInt64, _ word: UInt64) -> UInt64 {
        rotate(state &+ (word &* p2), 31) &* p1
    }

    @inline(__always)
    private static func merge(_ hash: UInt64, _ state: UInt64) -> UInt64 {
        ((hash ^ round(0, state)) &* p1) &+ p4
    }

    // 调用方保证至少还有 32 字节。输入可以从任意字节偏移开始。
    @inline(__always)
    private mutating func consume(_ ptr: UnsafeRawPointer) {
        a = Self.round(a, UInt64(littleEndian: ptr.loadUnaligned(as: UInt64.self)))
        b = Self.round(b, UInt64(littleEndian: ptr.loadUnaligned(fromByteOffset: 8, as: UInt64.self)))
        c = Self.round(c, UInt64(littleEndian: ptr.loadUnaligned(fromByteOffset: 16, as: UInt64.self)))
        d = Self.round(d, UInt64(littleEndian: ptr.loadUnaligned(fromByteOffset: 24, as: UInt64.self)))
    }

    mutating func update(_ bytes: UnsafeRawBufferPointer) {
        guard var ptr = bytes.baseAddress, !bytes.isEmpty else { return }
        var remaining = bytes.count
        let used = Int(length & 31)
        length &+= UInt64(remaining)
        if used != 0 {
            let copied = min(32 - used, remaining)
            withUnsafeMutableBytes(of: &tail) { buffer in
                buffer.baseAddress?.advanced(by: used).copyMemory(from: ptr, byteCount: copied)
            }
            guard used + copied == 32 else { return }
            withUnsafeBytes(of: tail) { buffer in
                if let start = buffer.baseAddress { consume(start) }
            }
            ptr += copied
            remaining -= copied
        }
        while remaining >= 32 {
            consume(ptr)
            ptr += 32
            remaining -= 32
        }
        if remaining > 0 {
            withUnsafeMutableBytes(of: &tail) { buffer in
                buffer.copyMemory(from: UnsafeRawBufferPointer(start: ptr, count: remaining))
            }
        }
    }

    func digest() -> UInt64 {
        var hash = Self.p5
        if length >= 32 {
            hash = Self.rotate(a, 1) &+ Self.rotate(b, 7) &+ Self.rotate(c, 12) &+ Self.rotate(d, 18)
            hash = Self.merge(Self.merge(Self.merge(Self.merge(hash, a), b), c), d)
        }
        hash &+= length

        // 只处理有效尾部，允许读取摘要后继续追加数据。
        withUnsafeBytes(of: tail) { buffer in
            let count = Int(length & 31)
            var offset = 0
            while offset + 8 <= count {
                let word = buffer.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                hash ^= Self.round(0, UInt64(littleEndian: word))
                hash = Self.rotate(hash, 27) &* Self.p1 &+ Self.p4
                offset += 8
            }
            if offset + 4 <= count {
                let word = buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                hash ^= UInt64(UInt32(littleEndian: word)) &* Self.p1
                hash = Self.rotate(hash, 23) &* Self.p2 &+ Self.p3
                offset += 4
            }
            while offset < count {
                hash ^= UInt64(buffer[offset]) &* Self.p5
                hash = Self.rotate(hash, 11) &* Self.p1
                offset += 1
            }
        }
        hash ^= hash >> 33
        hash &*= Self.p2
        hash ^= hash >> 29
        hash &*= Self.p3
        return hash ^ (hash >> 32)
    }
}
