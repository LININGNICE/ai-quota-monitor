import Contracts
import Testing

@Test(arguments: [(0.0, "0%"), (0.364, "0.36%"), (0.997, "1.0%"), (3.52, "3.5%"), (14.2, "14%")])
func speeds(value: Double, expected: String) { #expect(PaceFormat.speed(value) == expected) }

@Test(arguments: [(2.64, "2.6 倍"), (9.97, "10 倍"), (250, "100 倍以上"), (0.03, "0.1 倍以下")])
func multipliers(value: Double, expected: String) { #expect(PaceFormat.times(value) == expected) }
