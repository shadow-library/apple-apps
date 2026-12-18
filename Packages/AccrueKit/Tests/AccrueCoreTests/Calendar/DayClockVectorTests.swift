import AccrueCore
import Foundation
import Testing

@Suite("Day clock vectors", TestTimeLimit.standard)
struct DayClockVectorTests {
  private static func clock(_ input: FixtureValue) throws -> DayClock {
    let identifier = try input["zone"].string
    return DayClock(timeZone: try require(TimeZone(identifier: identifier), "Foundation has no zone \(identifier)"))
  }

  @Test("should read the local fields and UTC offset of an instant as ICU does")
  func zonedFields() throws {
    try CalendarVectors.check("zones.json", "zonedFieldsAt") { input in
      let fields = try Self.clock(input).zonedFields(at: try input["instant"].int64)
      return .object(["date": FixtureValue(fields.date), "minuteOfDay": .int(fields.minuteOfDay), "second": .int(fields.second)])
    }
    try CalendarVectors.check("zones.json", "offsetMinutesAt") { input in
      .int(try Self.clock(input).utcOffsetMinutes(at: try input["instant"].int64))
    }
  }

  @Test("should resolve local minutes through gaps and folds as the reference does")
  func localMinutes() throws {
    try CalendarVectors.check("zones.json", "instantAtLocalMinute") { input in
      let resolved = try Self.clock(input).resolve(minuteOfDay: try input["minuteOfDay"].int, on: try input["date"].localDate)
      return .object([
        "instant": FixtureValue(resolved.instantMillis), "date": FixtureValue(resolved.date), "minuteOfDay": .int(resolved.minuteOfDay),
        "resolution": .string(resolved.resolution.rawValue),
      ])
    }
  }

  @Test("should start and measure local days as the reference does")
  func localDays() throws {
    try CalendarVectors.check("zones.json", "startOfLocalDay") { input in
      FixtureValue(try Self.clock(input).startOfDay(try input["date"].localDate))
    }
    try CalendarVectors.check("zones.json", "localDayLengthMinutes") { input in
      .int(try Self.clock(input).dayLengthMinutes(try input["date"].localDate))
    }
  }

  @Test("should name only zone exclusions that carry a reason")
  func exclusionsAreListed() throws {
    let list = try CalendarVectors.load(ZoneExclusionList.self, "zone-exclusions.json")
    #expect(list.count == list.cases.count)
    #expect(list.cases.allSatisfy { !$0.reason.isEmpty })
  }
}
