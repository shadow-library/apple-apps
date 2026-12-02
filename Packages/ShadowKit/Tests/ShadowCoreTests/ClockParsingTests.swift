import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

/// The byte-array parsers the in-place ones replaced, kept as the oracle: the two must accept and reject exactly the same text.
private enum ArrayParsers {
  static func replica(_ text: String) -> ReplicaID? {
    let bytes = Array(text.utf8)
    guard bytes.count == 36 else { return nil }
    for (index, byte) in bytes.enumerated() {
      if [8, 13, 18, 23].contains(index) {
        guard byte == 0x2D else { return nil }
        continue
      }
      guard (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte) else { return nil }
    }
    return UUID(uuidString: text).map(ReplicaID.init)
  }

  static func timestamp(_ text: String) -> HLCTimestamp? {
    let bytes = Array(text.utf8)
    guard bytes.count == 66 else { return nil }
    let separators: [(Int, UInt8)] = [(4, 0x2D), (7, 0x2D), (10, 0x54), (13, 0x3A), (16, 0x3A), (19, 0x2E), (23, 0x5A), (24, 0x2D), (29, 0x2D)]
    guard separators.allSatisfy({ bytes[$0.0] == $0.1 }) else { return nil }
    guard
      let year = digits(bytes, 0..<4), let month = digits(bytes, 5..<7), let day = digits(bytes, 8..<10), let hour = digits(bytes, 11..<13),
      let minute = digits(bytes, 14..<16), let second = digits(bytes, 17..<19), let millis = digits(bytes, 20..<23), let counter = hex(bytes, 25..<29),
      (1...12).contains(month), (1...daysIn(month: month, year: year)).contains(day), hour < 24, minute < 60, second < 60,
      let replica = replica(String(decoding: bytes[30...], as: UTF8.self))
    else { return nil }
    let shifted = month <= 2 ? year - 1 : year
    let era = (shifted >= 0 ? shifted : shifted - 399) / 400
    let yearOfEra = shifted - era * 400
    let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
    let days = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    let wall = days * 86_400_000 + ((hour * 60 + minute) * 60 + second) * 1_000 + millis
    return HLCTimestamp(wallMillis: wall, counter: UInt16(counter), replica: replica)
  }

  private static func daysIn(month: Int64, year: Int64) -> Int64 {
    switch month {
    case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
    case 4, 6, 9, 11: 30
    default: 31
    }
  }

  private static func digits(_ bytes: [UInt8], _ range: Range<Int>) -> Int64? {
    var value: Int64 = 0
    for index in range {
      guard (0x30...0x39).contains(bytes[index]) else { return nil }
      value = value * 10 + Int64(bytes[index] - 0x30)
    }
    return value
  }

  private static func hex(_ bytes: [UInt8], _ range: Range<Int>) -> Int? {
    var value = 0
    for index in range {
      guard let digit = Array("0123456789abcdef".utf8).firstIndex(of: bytes[index]) else { return nil }
      value = value * 16 + digit
    }
    return value
  }
}

private let mutationBytes = Array("0129afgAF-:.TZz \u{7F}".utf8) + [0x80, 0xC3, 0xD9, 0xE2]

/// Canonical text with one to three bytes replaced, removed or inserted, or a field pushed to its calendar edge.
private func mutated(_ text: String, _ generator: inout SeededGenerator) -> String {
  var bytes = Array(text.utf8)
  for _ in 0..<generator.int(in: 1...3) {
    let index = generator.int(in: 0...(bytes.count - 1))
    switch generator.int(in: 0...5) {
    case 0: bytes.remove(at: index)
    case 1: bytes.insert(generator.pick(from: mutationBytes), at: index)
    case 2 where bytes.count >= 23: bytes.replaceSubrange(5..<10, with: Array(generator.pick(from: ["02-29", "02-30", "04-31", "12-31", "00-10", "13-01"]).utf8))
    default: bytes[index] = generator.pick(from: mutationBytes)
    }
    if bytes.isEmpty { break }
  }
  return String(decoding: bytes, as: UTF8.self)
}

@Suite("Clock and replica text parsing", TestTimeLimit.quick)
struct ClockParsingTests {
  @Test("should accept and reject exactly the replica ids the byte-array parser did")
  func shouldAgreeOnReplicaIDs() throws {
    try forAll(iterations: 5_000) { generator in
      let canonical = ReplicaID(UUID(uuid: ReplicaIDTests.randomUUIDBytes(&generator))).description
      let text = generator.chance(0.1) ? canonical : mutated(canonical, &generator)
      #expect(ReplicaID(text) == ArrayParsers.replica(text), "\(text)")
      #expect(ReplicaID(Substring(text).description) == ArrayParsers.replica(text))
    }
  }

  @Test("should accept and reject exactly the timestamps the byte-array parser did")
  func shouldAgreeOnTimestamps() throws {
    try forAll(iterations: 5_000) { generator in
      let canonical = try HLCTimestampTests.randomTimestamp(&generator).description
      let text = generator.chance(0.1) ? canonical : mutated(canonical, &generator)
      let parsed = HLCTimestamp(text)
      #expect(parsed == ArrayParsers.timestamp(text), "\(text)")
      if let parsed { #expect(parsed.description == text) }
    }
  }

  @Test("should parse text bridged from an NSString")
  func shouldParseBridgedText() throws {
    let text = "2026-11-16T09:12:44.118Z-0003-0193a1b2-7c3d-7e4f-8a5b-6c7d8e9f0a1b"
    let bridged = NSMutableString(string: text) as String
    #expect(HLCTimestamp(bridged)?.description == text)
    #expect(ReplicaID(String(bridged.dropFirst(30)))?.description == String(text.dropFirst(30)))
  }
}
