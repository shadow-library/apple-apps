import Foundation
import ShadowCore

/// What a read of a database depends on beside its records: the day, the owner's week and language, and how formulas are compiled.
public struct DatabaseContext: Sendable {
  /// What a screen showing a database, a row or a card observes.
  public static let kinds: Set<FolioKind> = [.page, .cell, .property, .option, .view, .tag, .pageTag]

  public var today: CivilDate
  /// Minutes since midnight.
  public var minute: Int
  /// Created and edited times are shown in it.
  public var zone: TimeZone
  /// ISO weekday, 1 for Monday.
  public var firstWeekday: Int
  /// Orders text and nothing else; two devices that sort alike use the same one.
  public var locale: Locale
  /// Nil leaves every formula with `ComputedValue.formulasUnavailable`.
  public var formulas: FormulaCompiler?

  public init(
    today: CivilDate, minute: Int = 0, zone: TimeZone = .gmt, firstWeekday: Int = 1, locale: Locale = Locale(identifier: "en_US"), formulas: FormulaCompiler? = nil
  ) {
    self.today = today
    self.minute = minute
    self.zone = zone
    self.firstWeekday = (1...7).contains(firstWeekday) ? firstWeekday : 1
    self.locale = locale
    self.formulas = formulas
  }

  public init(_ moment: EditMoment, firstWeekday: Int = 1, locale: Locale = Locale(identifier: "en_US"), formulas: FormulaCompiler? = nil) {
    self.init(today: moment.today, minute: moment.minute, zone: moment.zone, firstWeekday: firstWeekday, locale: locale, formulas: formulas)
  }

  func date(ofMillis millis: Int64) -> DateValue {
    let instant = Date(timeIntervalSince1970: Double(millis) / 1000)
    let seconds = Int(instant.timeIntervalSince1970.rounded(.down)) + zone.secondsFromGMT(for: instant)
    let day = Int((Double(seconds) / 86_400).rounded(.down))
    return DateValue(CivilDate(dayNumber: day), minute: (seconds - day * 86_400) / 60)
  }
}

extension ComputedValue {
  /// The value takes part in its own making, through formulas or rollups.
  public static let loop: ComputedValue = .error("folio.value.loop")
  /// The relation or the field a rollup looks up is gone.
  public static let brokenRollup: ComputedValue = .error("folio.value.broken_rollup")
  /// A formula names a property that is gone.
  public static let absentProperty: ComputedValue = .error("folio.value.absent_property")
  /// A newer build wrote a value or a type this one does not know.
  public static let unsupported: ComputedValue = .error("folio.value.unsupported")
  public static let formulasUnavailable: ComputedValue = .error("folio.value.formulas_unavailable")
}
