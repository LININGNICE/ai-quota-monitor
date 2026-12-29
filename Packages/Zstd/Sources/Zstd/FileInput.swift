import Darwin

/// 只保留两个块的输入空间。返回的游标在下一次读取文件前有效。
final class FileInput {
    private let descriptor: Int32
    private static let capacity = 2 * FrameHeader.maxBlock
    private let storage: UnsafeMutableRawPointer
    private var offset = 0
    private var end = 0

    init(path: String) throws {
        guard !path.utf8.contains(0) else { throw ZstdError.cannotOpen }
        let fd = open(path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw ZstdError.cannotOpen }
        descriptor = fd
        storage = .allocate(byteCount: Self.capacity, alignment: 16)
    }

    deinit {
        close(descriptor)
        storage.deallocate()
    }

    private func refill(_ count: Int) throws -> Bool {
        guard count <= Self.capacity else { throw ZstdError.invalidFormat }
        end -= offset
        if end > 0 { memmove(storage, storage + offset, end) }
        offset = 0
        while end < count {
            let received = read(descriptor, storage + end, Self.capacity - end)
            if received == 0 { return false }
            if received < 0 {
                if errno == EINTR { continue }
                throw ZstdError.cannotRead
            }
            end += received
        }
        return true
    }

    func hasMore() throws -> Bool {
        if offset < end { return true }
        return try refill(1)
    }

    func take(_ count: Int) throws -> ByteCursor {
        guard count >= 0 else { throw ZstdError.invalidFormat }
        if count > end - offset {
            guard try refill(count) else { throw ZstdError.truncated }
        }
        let bytes = ByteCursor(pointer: storage + offset, count: count)
        offset += count
        return bytes
    }

    func integer(_ width: Int) throws -> UInt64 {
        let source = try take(width)
        var value: UInt64 = 0
        for index in 0..<width {
            value |= UInt64(source.pointer.load(fromByteOffset: index, as: UInt8.self)) << (index * 8)
        }
        return value
    }

    func skip(_ length: Int) throws {
        var remaining = length
        while remaining > 0 {
            let chunk = min(remaining, Self.capacity)
            _ = try take(chunk)
            remaining -= chunk
        }
    }
}

/// 块内读取始终受当前子段的长度约束，不能借用下一段的数据。
struct ByteCursor {
    private(set) var pointer: UnsafeRawPointer
    private(set) var count: Int

    mutating func take(_ length: Int) throws -> ByteCursor {
        guard length >= 0, length <= count else { throw ZstdError.invalidFormat }
        let result = ByteCursor(pointer: pointer, count: length)
        pointer += length
        count -= length
        return result
    }

    mutating func byte() throws -> Int {
        Int(try take(1).pointer.load(as: UInt8.self))
    }

    mutating func littleEndian(_ width: Int) throws -> Int {
        let bytes = try take(width)
        var value = 0
        for index in 0..<width {
            value |= Int(bytes.pointer.load(fromByteOffset: index, as: UInt8.self)) << (index * 8)
        }
        return value
    }
}
