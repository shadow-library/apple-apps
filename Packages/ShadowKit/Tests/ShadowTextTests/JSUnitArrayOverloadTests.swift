import Foundation
import Testing

@testable import ShadowText

@Suite("JS unit-array overloads", TestTimeLimit.quick)
struct JSUnitArrayOverloadTests {
  @Test func shouldAgreeWithTheStringMethods() {
    let text = "a😀b😀c"
    let units = text.jsCodeUnits
    for needle in ["", "a", "😀", "b😀", "z", "😀c", String(UnicodeScalar(0x61)!)] {
      for position in [-3, 0, 1, 2, 5, 8, 99] {
        #expect(JSText.startsWith(units, needle.jsCodeUnits, at: position) == text.jsStartsWith(needle, position))
        #expect(JSText.endsWith(units, needle.jsCodeUnits, at: position) == text.jsEndsWith(needle, position))
      }
      #expect(JSText.endsWith(units, needle.jsCodeUnits) == text.jsEndsWith(needle))
    }
  }

  @Test func shouldMatchARegexOnPreparedUnitsLikeOnTheString() throws {
    let regex = try JSRegex("b(.)", flags: "u")
    let text = "ab😀b"
    let units = text.jsCodeUnits
    #expect(regex.exec(in: units) == regex.exec(text))
    #expect(regex.test(in: units) == regex.test(text))
    #expect(regex.exec(in: units, from: 3) == nil)
    #expect(!regex.test(in: units, from: 3))
  }

  @Test func shouldScanALongTextByUnitsWithoutRecopyingIt() {
    let text = String(repeating: "ab", count: 200_000) + "needle"
    let units = text.jsCodeUnits
    let needle = "needle".jsCodeUnits
    var position = 0
    var hits = 0
    while true {
      let found = JSText.indexOf(needle, in: units, from: position)
      if found == -1 { break }
      hits += 1
      position = found + 1
    }
    #expect(hits == 1)
  }
}
