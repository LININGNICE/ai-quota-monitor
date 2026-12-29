import Foundation
import Testing
import Zstd

private let magic = Data([0x28, 0xB5, 0x2F, 0xFD])

private func fixture(_ encoded: String) throws -> Data {
    try #require(Data(base64Encoded: encoded.replacingOccurrences(of: "\n", with: "")))
}

private func temporaryFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("zstd-test-\(UUID().uuidString)")
}

private func withFrame<T>(_ bytes: Data, _ body: (String) throws -> T) throws -> T {
    let file = temporaryFile()
    defer { try? FileManager.default.removeItem(at: file) }
    try bytes.write(to: file)
    return try body(file.path)
}

private func decode(_ bytes: Data) throws -> Data {
    try withFrame(bytes) { path in
        var output = Data()
        try Zstd.decompress(fileAt: path) { output.append(contentsOf: $0) }
        return output
    }
}

private func randomBytes() -> Data {
    var state: UInt32 = 17
    return Data(
        (0..<257).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return UInt8(state >> 24)
        })
}

private func records() -> Data {
    let text = (0..<180).map { index in
        let value = String(repeating: "a", count: index % 19)
        return "{\"id\":\(index),\"group\":\(index % 13),\"value\":\"\(value)\"}\n"
    }.joined()
    return Data(text.utf8)
}

@Test func decodesNodeFrames() throws {
    let samples: [(String, String, Data)] = [
        (Frames.emptyPlain, Frames.emptyChecked, Data()),
        (Frames.tinyPlain, Frames.tinyChecked, Data([255])),
        (Frames.randomPlain, Frames.randomChecked, randomBytes()),
        (Frames.repeatedPlain, Frames.repeatedChecked, Data(String(repeating: "xyz", count: 100_000).utf8)),
        (Frames.records1Plain, Frames.records1Checked, records()),
        (Frames.records3Plain, Frames.records3Checked, records()),
        (Frames.records19Plain, Frames.records19Checked, records()),
    ]
    for (plain, checked, expected) in samples {
        #expect(try decode(fixture(plain)) == expected)
        #expect(try decode(fixture(checked)) == expected)
    }
}

@Test func retainsDistantMatchesAcrossBlocks() throws {
    let prefix = randomBytes()
    let expected = prefix + Data(repeating: 90, count: 400_000) + prefix
    #expect(try decode(fixture(Frames.farChecked)) == expected)
}

@Test func wrapsOneKiBWindowWithoutContentSize() throws {
    #expect(try decode(fixture(Frames.smallWindow)) == records())
}

@Test func skipsMetadataAndResetsBetweenFrames() throws {
    let skip = Data([0x5F, 0x2A, 0x4D, 0x18, 4, 0, 0, 0]) + magic
    let emptySkip = Data([0x50, 0x2A, 0x4D, 0x18, 0, 0, 0, 0])
    let first = try fixture(Frames.records1Checked)
    let second = try fixture(Frames.randomChecked)
    let input = emptySkip + first + skip + second + emptySkip
    #expect(try decode(input) == records() + randomBytes())
    #expect(throws: ZstdError.truncated) { try decode(skip.dropLast()) }
}

@Test func decodesMaximumRawAndRunLengthBlocks() throws {
    // 128 KiB 窗口。原始块和 RLE 块各自恰好占满窗口。
    let header = magic + Data([0, 0x38])
    let raw = Data(repeating: 33, count: 131_072)
    let input = header + Data([0, 0, 16]) + raw + Data([3, 0, 16, 42])
    #expect(try decode(input) == raw + Data(repeating: 42, count: 131_072))
}

@Test func readsEightByteContentSize() throws {
    let frame = magic + Data([0xE0, 1, 0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 42])
    #expect(try decode(frame) == Data([42]))
    #expect(throws: ZstdError.invalidFormat) { try decode(frame + Data([1, 2, 3, 4])) }
}

@Test func reportsFrameErrors() throws {
    #expect(throws: ZstdError.cannotOpen) {
        try Zstd.decompress(fileAt: temporaryFile().path) { _ in }
    }
    #expect(throws: ZstdError.self) { try decode(Data()) }
    #expect(throws: ZstdError.invalidFormat) { try decode(Data([1, 2, 3, 4])) }
    #expect(throws: ZstdError.unsupported) { try decode(magic + Data([0x21, 1, 0, 1, 0, 0])) }
    let malformed: [[UInt8]] = [
        [0x28, 0, 1, 0, 0],  // 保留位
        [0x20, 0, 7, 0, 0],  // 保留块类型
        [0x20, 2, 9, 0, 0, 42],  // 声明 2 字节，实际只有 1 字节
        [0, 0x38, 11, 0, 16, 42],  // RLE 块超出 128 KiB
    ]
    for suffix in malformed {
        #expect(throws: ZstdError.invalidFormat) { try decode(magic + Data(suffix)) }
    }
}

@Test func detectsTruncatedHeadersBlocksAndChecksums() throws {
    let frame = try fixture(Frames.repeatedChecked)
    for end in 1..<frame.count {
        #expect(throws: ZstdError.truncated, "长度 \(end)") { try decode(frame.prefix(end)) }
    }
}

@Test func checksEachFrameChecksum() throws {
    let valid = try fixture(Frames.tinyChecked)
    var corrupt = valid
    corrupt[corrupt.count - 1] ^= 1
    #expect(throws: ZstdError.checksumMismatch) { try decode(valid + corrupt) }
}

@Test func toleratesSingleByteMutations() throws {
    let frame = try fixture(Frames.records19Checked)
    let expected = records()
    for index in frame.indices {
        var changed = frame
        changed[index] ^= 1
        do {
            let output = try decode(changed)
            // 修改未使用的位时，合法帧仍应还原为相同内容。
            #expect(output == expected, "偏移 \(index)")
        } catch is ZstdError {
            continue
        }
    }
}

@Test func propagatesCallbackErrorsImmediately() throws {
    enum Stop: Error { case requested }
    var count = 0
    let frame = try fixture(Frames.repeatedChecked)
    try withFrame(frame + frame) { path -> Void in
        #expect(throws: Stop.requested) {
            try Zstd.decompress(fileAt: path) { _ in
                count += 1
                throw Stop.requested
            }
        }
    }
    #expect(count == 1)
}

@Test func reusesFourStreamHuffmanTableOnlyWithinFrame() throws {
    let header = magic + Data([0, 0])
    // 两个权重为 1 的符号。四条流各输出 10 个交替字节，第二块省略码表并反转交替顺序。
    let jumps = Data([2, 0, 2, 0, 2, 0])
    let first = Data([0xA4, 0, 0, 0x86, 2, 4, 0x80, 0x10]) + jumps + Data([85, 5, 85, 5, 85, 5, 85, 5, 0])
    let treeless = Data([0x95, 0, 0, 0x87, 0x82, 3]) + jumps + Data([170, 6, 170, 6, 170, 6, 170, 6, 0])
    let frame = header + first + treeless
    let alternating = Data((0..<40).map { UInt8($0 % 2) })
    #expect(try decode(frame) == alternating + Data(alternating.reversed()))
    #expect(throws: ZstdError.invalidFormat) { try decode(frame + header + treeless) }
}

@Test func reusesRunLengthSequenceTablesOnlyWithinFrame() throws {
    let header = magic + Data([0, 0])
    // 0x54 将 LL、OF、ML 都设为 RLE，0xFC 复用三张表。每块先输出一个字面量，再复制三字节。
    let first = Data([0x44, 0, 0, 8, 65, 1, 0x54, 1, 0, 0, 1])
    let repeatTables = Data([0x2D, 0, 0, 8, 66, 1, 0xFC, 1])
    let frame = header + first + repeatTables
    #expect(try decode(frame) == Data("AAAABBBB".utf8))
    #expect(throws: ZstdError.invalidFormat) { try decode(frame + header + repeatTables) }

    // 无字面量且偏移值为 3 时取 rep1 - 1，此处结果为非法的 0。
    let zeroDistance = Data([0x3D, 0, 0, 0, 1, 0x54, 0, 1, 0, 3])
    #expect(throws: ZstdError.invalidFormat) { try decode(header + first + zeroDistance) }
}

@Test func enforcesWindowLimit() throws {
    // 指数 17 对应 128 MiB，尾数加一使窗口增至 144 MiB。
    #expect(try decode(magic + Data([0, 0x88, 9, 0, 0, 42])) == Data([42]))
    #expect(throws: ZstdError.unsupported) { try decode(magic + Data([0, 0x89, 9, 0, 0, 42])) }
}
