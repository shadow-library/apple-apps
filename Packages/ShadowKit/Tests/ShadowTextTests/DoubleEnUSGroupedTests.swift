import ShadowTestSupport
import Testing

@testable import ShadowText

@Suite("Double.enUSGrouped", TestTimeLimit.quick)
struct DoubleEnUSGroupedTests {
  static let edgeCases: [Double] = [
    .infinity, -.infinity, .nan, 0, -0.0, -0.0004, 0.0004, 0.0005, -0.0005, 0.0015, 2.0005, 999_999.9995, 1_234_567.891, -1_234_567.8915, 1e21, 1.5e300, 5e-324, -1e-7,
    0.0004999, .greatestFiniteMagnitude, 123_456_789_012_345_680_000, 0.1, 1000, 999.9996, 0.9995, 9.9995, 99_999_999.9995,
  ]

  @Test func shouldWriteInfinitiesNaNAndNegativeZeroAsIntlDoes() {
    #expect(Double.infinity.enUSGrouped == "∞")
    #expect((-Double.infinity).enUSGrouped == "-∞")
    #expect(Double.nan.enUSGrouped == "NaN")
    #expect((-0.0).enUSGrouped == "-0")
    #expect((-0.0004).enUSGrouped == "-0")
    #expect(0.0004.enUSGrouped == "0")
  }

  @Test func shouldMatchIntlOnEdgeCases() throws {
    let oracle = try JSOracle()
    for value in Self.edgeCases {
      try expectSame(value.enUSGrouped, oracle.call("x => x.toLocaleString('en-US')", .number(value)), "\(value)")
    }
  }

  @Test func shouldMatchIntlOnRandomNumbers() throws {
    let oracle = try JSOracle()
    try forAll(iterations: 500, seed: 0xD03_0901) { random in
      let value = random.jsDouble()
      try expectSame(value.enUSGrouped, oracle.call("x => x.toLocaleString('en-US')", .number(value)), "\(value)")
    }
  }
}
