/// RFC 8878 §3.1.1.3.2 的符号基值和附加位数。
struct SymbolCode {
    let base: Int
    let bits: Int

    init(_ base: Int, _ bits: Int = 0) {
        self.base = base
        self.bits = bits
    }

    static let weights = (0...255).map { SymbolCode($0) }
}

/// 每类符号的取值、精度上限和预定义分布。预定义表只构造一次。
struct SequenceAlphabet {
    private enum Mode: Int {
        case predefined, runLength, compressed, repeatPrevious
    }

    let codes: [SymbolCode]
    let maxLog: Int
    private let predefined: Result<FSETable, Error>

    private init(_ codes: [SymbolCode], maxLog: Int, log: Int, counts: [Int]) {
        self.codes = codes
        self.maxLog = maxLog
        predefined = Result { try FSETable.build(log: log, counts: counts, codes: codes) }
    }

    static let literals = SequenceAlphabet(
        (0...15).map { SymbolCode($0) }
            + [
                SymbolCode(16, 1), SymbolCode(18, 1), SymbolCode(20, 1), SymbolCode(22, 1),
                SymbolCode(24, 2), SymbolCode(28, 2), SymbolCode(32, 3), SymbolCode(40, 3), SymbolCode(48, 4),
            ] + (6...16).map { SymbolCode(1 << $0, $0) },
        maxLog: 9, log: 6,
        counts: [
            4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1,
            2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1, -1, -1, -1, -1,
        ])

    static let offsets = SequenceAlphabet(
        (0...31).map { SymbolCode(1 << $0, $0) },
        maxLog: 8, log: 5,
        counts: [
            1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1,
            1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1,
        ])

    static let matches = SequenceAlphabet(
        (3...34).map { SymbolCode($0) }
            + [
                SymbolCode(35, 1), SymbolCode(37, 1), SymbolCode(39, 1), SymbolCode(41, 1),
                SymbolCode(43, 2), SymbolCode(47, 2), SymbolCode(51, 3), SymbolCode(59, 3),
                SymbolCode(67, 4), SymbolCode(83, 4), SymbolCode(99, 5),
            ] + (7...16).map { SymbolCode((1 << $0) + 3, $0) },
        maxLog: 9, log: 6,
        counts: [
            1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1,
            1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
            1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1,
            -1, -1, -1, -1, -1,
        ])

    func table(_ mode: Int, from input: inout ByteCursor, previous: FSETable?) throws -> FSETable {
        guard let encoding = Mode(rawValue: mode) else { throw ZstdError.invalidFormat }
        switch encoding {
        case .predefined:
            return try predefined.get()
        case .runLength:
            let symbol = try input.byte()
            guard symbol < codes.count else { throw ZstdError.invalidFormat }
            return FSETable(log: 0, entries: [FSEEntry(codes[symbol])])
        case .compressed:
            return try FSETable.read(&input, maxLog: maxLog, codes: codes)
        case .repeatPrevious:
            guard let previous else { throw ZstdError.invalidFormat }
            return previous
        }
    }
}
