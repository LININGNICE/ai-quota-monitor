/// RFC 8878 §3.1.1.1。大于本地窗口的内容长度仍可用多块流式处理。
struct FrameHeader {
    static let maxBlock = 128 << 10
    private static let maxWindow: UInt64 = 128 << 20
    private static let twoByteSizeBias: UInt64 = 256

    // 位 4 未使用，解码时忽略。位 3 为保留位，必须为零。
    private enum Flag {
        static let singleSegment = 0x20
        static let reserved = 0x08
        static let checksum = 0x04
        static let dictionary = 0x03
    }

    let window: Int
    let contentSize: UInt64?
    let hasChecksum: Bool

    var blockLimit: Int { min(window, Self.maxBlock) }

    init(_ input: FileInput) throws {
        let descriptor = Int(try input.integer(1))
        let singleSegment = descriptor & Flag.singleSegment != 0
        hasChecksum = descriptor & Flag.checksum != 0
        guard descriptor & Flag.reserved == 0 else { throw ZstdError.invalidFormat }

        var windowBytes: UInt64 = 0
        if !singleSegment {
            let code = try input.integer(1)
            // 高五位为相对 1 KiB 的指数，低三位指定额外的八分之一份数。
            let base: UInt64 = 1 << (10 + (code >> 3))
            windowBytes = base + (base >> 3) * (code & 7)
        }

        let dictionaryFlag = descriptor & Flag.dictionary
        if dictionaryFlag != 0 {
            _ = try input.integer(1 << (dictionaryFlag - 1))
            throw ZstdError.unsupported
        }
        let sizeFlag = descriptor >> 6
        if sizeFlag == 0 && !singleSegment {
            contentSize = nil
        } else {
            let encoded = try input.integer(1 << sizeFlag)
            let size = encoded + (sizeFlag == 1 ? Self.twoByteSizeBias : 0)
            contentSize = size
            if singleSegment { windowBytes = size }
        }
        guard windowBytes <= Self.maxWindow else { throw ZstdError.unsupported }
        window = Int(windowBytes)
    }
}
