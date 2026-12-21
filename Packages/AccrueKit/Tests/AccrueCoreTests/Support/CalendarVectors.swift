import AccrueCore
import Foundation
import Testing

struct ZoneExclusion: Decodable {
  let function: String
  let id: String
  let reason: String
}

struct ZoneExclusionList: Decodable {
  let tzdata: String
  let count: Int
  let cases: [ZoneExclusion]
}

struct CalendarDivergence: Decodable {
  let function: String
  let input: String
  let reference: Int
  let exact: Int
  let reason: String
}

struct CalendarDivergenceList: Decodable {
  let count: Int
  let cases: [CalendarDivergence]
}

/// Morocco moved to UTC for good on 2026-09-20. A system whose tzdata predates that decision (macOS 27.0) still answers the old rules, so the vectors from
/// that day on are checked only where the system knows it.
enum MoroccoZoneChange {
  private static let zone = "Africa/Casablanca"
  private static let firstDay = "2026-09-20"
  private static let instantMillis: Int64 = 1_789_866_000_000

  static let isKnown = TimeZone(identifier: zone)?.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(instantMillis / 1000))) == 0

  static func covers(_ input: FixtureValue) throws -> Bool {
    guard case .object(let members) = input, members["zone"] == .string(zone) else { return false }
    if let instant = members["instant"] { return try instant.int64 >= instantMillis }
    return try members["date"].map { try $0.string >= firstDay } ?? false
  }
}

enum CalendarVectors {
  static func load<Value: Decodable>(_ type: Value.Type, _ file: String) throws -> Value {
    try JSONDecoder().decode(type, from: AccrueStoreFixture.fixture("calendar/\(file)"))
  }

  static func cases(_ file: String, _ function: String) throws -> [VectorCase] {
    let groups = try load([String: [VectorCase]].self, file)
    guard let cases = groups[function], !cases.isEmpty else { throw FixtureError.malformed("\(file) has no \(function) cases") }
    return cases
  }

  static func check(
    _ file: String, _ function: String, sourceLocation: SourceLocation = #_sourceLocation, evaluate: (FixtureValue) throws -> FixtureValue
  ) throws {
    let excluded = Set(try load(ZoneExclusionList.self, "zone-exclusions.json").cases.filter { $0.function == function }.map(\.id))
    let vectors = try cases(file, function)
    var mismatches: [String] = []
    var mismatchedIDs: [String] = []
    for vector in vectors where !excluded.contains(vector.id) {
      if !MoroccoZoneChange.isKnown, try MoroccoZoneChange.covers(vector.input) { continue }
      let native: FixtureValue
      do {
        native = try evaluate(vector.input)
      } catch let error as CalendarError {
        native = .string("error: \(error.code)")
      }
      guard native != vector.output else { continue }
      mismatches.append("\(vector.id): native \(native) reference \(vector.output) for \(vector.input)")
      mismatchedIDs.append(vector.id)
    }
    #expect(excluded.isSubset(of: Set(vectors.map(\.id))), "zone exclusions name vectors that do not exist", sourceLocation: sourceLocation)
    #expect(mismatches.isEmpty, Comment(rawValue: failureMessage(file, function, vectors.count, mismatches, mismatchedIDs)), sourceLocation: sourceLocation)
  }

  private static func failureMessage(_ file: String, _ function: String, _ total: Int, _ mismatches: [String], _ ids: [String]) -> String {
    var message = "\(mismatches.count) of \(total) mismatch, first: \(mismatches.prefix(10).joined(separator: "\n"))"
    guard file == "zones.json" else { return message }
    message += "\nIf these zones changed in the system tzdata (the fixture comes from ICU 78.1), add each id to zone-exclusions.json with function \"\(function)\" and a reason:"
    message += "\n\(ids.joined(separator: "\n"))"
    return message
  }
}

extension FixtureValue {
  var localDate: LocalDate {
    get throws {
      guard let date = LocalDate(isoString: try string) else { throw FixtureError.malformed("\(self) is not a yyyy-MM-dd date") }
      return date
    }
  }

  var int64: Int64 {
    get throws { Int64(try int) }
  }

  var weekday: LocalDate.Weekday {
    get throws {
      guard let weekday = LocalDate.Weekday(rawValue: try int) else { throw FixtureError.malformed("\(self) is not an ISO weekday") }
      return weekday
    }
  }

  init(_ date: LocalDate) {
    self = .string(date.isoString)
  }

  init(_ instant: Int64) {
    self = .int(Int(instant))
  }
}

func require<Value>(_ value: Value?, _ detail: @autoclosure () -> String) throws -> Value {
  guard let value else { throw FixtureError.malformed(detail()) }
  return value
}
