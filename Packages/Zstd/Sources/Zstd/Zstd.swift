import Darwin

/// 读取和解压 Zstandard 文件时可能发生的错误。
public enum ZstdError: Error, Equatable {
    /// 无法打开输入文件。
    case cannotOpen
    /// 读取文件时发生了系统错误。
    case cannotRead
    /// 文件头、块内容或解码状态不符合格式要求。
    case invalidFormat
    /// 文件在帧或块结束前被截断。
    case truncated
    /// 帧指定了字典或要求超过 128 MiB 的窗口。
    case unsupported
    /// 帧尾校验和与解压数据不符。
    case checksumMismatch
}

/// 只读的 Zstandard 流式解码器。
public enum Zstd {
    private enum BlockType: Int {
        case raw, runLength, compressed
    }

    /// 依次解压文件中的所有帧，跳过可跳过帧。输出指针仅在本次回调期间有效。
    /// 帧尾检查可能在交付数据后失败。回调抛出的错误会直接传给调用方。
    public static func decompress(fileAt path: String, onOutput: (UnsafeRawBufferPointer) throws -> Void) throws {
        let input = try FileInput(path: path)
        let magic: UInt64 = 0xFD2F_B528
        let skippable: ClosedRange<UInt64> = 0x184D_2A50...0x184D_2A5F

        repeat {
            switch try input.integer(4) {
            case magic:
                let header = try FrameHeader(input)
                try decode(header, from: input, onOutput: onOutput)
            case skippable:
                let length = try input.integer(4)
                try input.skip(Int(length))
            default:
                throw ZstdError.invalidFormat
            }
        } while try input.hasMore()
    }

    private static func decode(
        _ header: FrameHeader, from input: FileInput, onOutput: (UnsafeRawBufferPointer) throws -> Void
    ) throws {
        let decoder = BlockDecoder()
        let history = History(window: header.window, blockLimit: header.blockLimit)
        var checksum = XXH64()
        var total: UInt64 = 0
        var last = false

        repeat {
            let bits = Int(try input.integer(3))
            last = bits & 1 != 0
            let size = bits >> 3
            guard let kind = BlockType(rawValue: (bits >> 1) & 3), size <= header.blockLimit else {
                throw ZstdError.invalidFormat
            }
            history.beginBlock()
            let output = history.start + history.position
            let count: Int
            switch kind {
            case .raw:
                let raw = try input.take(size)
                output.copyMemory(from: raw.pointer, byteCount: size)
                count = size
            case .runLength:
                let byte = try input.integer(1)
                memset(output, Int32(byte), size)
                count = size
            case .compressed:
                var block = try input.take(size)
                count = try decoder.decode(&block, history: history)
            }

            guard UInt64(count) <= UInt64.max - total else { throw ZstdError.invalidFormat }
            total += UInt64(count)
            if let expected = header.contentSize, total > expected || (last && total != expected) {
                throw ZstdError.invalidFormat
            }
            if count > 0 {
                let bytes = UnsafeRawBufferPointer(start: output, count: count)
                if header.hasChecksum { checksum.update(bytes) }
                try onOutput(bytes)
                history.position += count
            }
        } while !last

        if header.hasChecksum {
            let expected = try input.integer(4)
            guard UInt32(expected) == UInt32(truncatingIfNeeded: checksum.digest()) else {
                throw ZstdError.checksumMismatch
            }
        }
    }
}
