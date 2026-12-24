import Foundation
import ShadowCore

/// A decimal kept as the text it is written in, since synced JSON holds no fractions.
public enum DecimalText {
  private static let locale = Locale(identifier: "en_US_POSIX")

  public static func string(_ number: Decimal) -> String {
    var number = number
    return NSDecimalString(&number, locale)
  }

  /// Digits with an optional sign, point and exponent, and nothing else.
  public static func number(_ text: String) -> Decimal? {
    guard text.wholeMatch(of: /[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d{1,3})?/) != nil, let number = Decimal(string: text, locale: locale), number.isFinite else { return nil }
    return number
  }
}

/// What a row holds for one property. A value whose kind is not the property's type any more is converted when it is read, never when the type changes, so a type
/// changed by mistake loses nothing.
public enum CellValue: Hashable, Sendable {
  case text(RichText)
  case number(Decimal)
  case option(OptionID)
  case options([OptionID])
  case date(DateValue)
  case checkbox(Bool)
  case url(String)
  case email(String)
  case phone(String)
  case files([FileReference])
  case relation([PageID])
  case unknown(JSONValue)

  public var isEmpty: Bool {
    switch self {
    case .text(let text): text.isEmpty
    case .options(let ids): ids.isEmpty
    case .url(let text), .email(let text), .phone(let text): text.isEmpty
    case .files(let files): files.isEmpty
    case .relation(let pages): pages.isEmpty
    case .checkbox(let isOn): !isOn
    case .number, .option, .date, .unknown: false
    }
  }
}

extension CellValue: StoredValue {
  public init?(stored: JSONValue) {
    guard let members = stored.objectValue, members.count == 1, let (name, value) = members.first else {
      self = .unknown(stored)
      return
    }
    let read: CellValue? =
      switch name {
      case "text": RichText(stored: value).map { .text($0) }
      case "number": value.stringValue.flatMap(DecimalText.number).map { .number($0) }
      case "option": OptionID(stored: value).map { .option($0) }
      case "options": [OptionID](stored: value).map { .options($0) }
      case "date": DateValue(stored: value).map { .date($0) }
      case "checkbox": value.boolValue.map { .checkbox($0) }
      case "url": value.stringValue.map { .url($0) }
      case "email": value.stringValue.map { .email($0) }
      case "phone": value.stringValue.map { .phone($0) }
      case "files": [FileReference](stored: value).map { .files($0) }
      case "relation": [PageID](stored: value).map { .relation($0) }
      default: nil
      }
    self = read ?? .unknown(stored)
  }

  public var stored: JSONValue {
    switch self {
    case .text(let text): .object(["text": text.stored])
    case .number(let number): .object(["number": .string(DecimalText.string(number))])
    case .option(let id): .object(["option": id.stored])
    case .options(let ids): .object(["options": ids.stored])
    case .date(let date): .object(["date": date.stored])
    case .checkbox(let isOn): .object(["checkbox": .bool(isOn)])
    case .url(let text): .object(["url": .string(text)])
    case .email(let text): .object(["email": .string(text)])
    case .phone(let text): .object(["phone": .string(text)])
    case .files(let files): .object(["files": files.stored])
    case .relation(let pages): .object(["relation": pages.stored])
    case .unknown(let json): json
    }
  }
}
