import FolioCore
import Foundation

/// How a property is edited.
nonisolated enum CellEditorKind: Equatable {
  /// What is typed on one line, which decides the keyboard and what fits.
  enum TextInput: Equatable {
    case title, words, url, email, phone
    case number(NumberStyle)
  }

  case text(TextInput)
  case options(PropertyID, many: Bool)
  case date
  case check
  case files(PropertyID)
  case relation(PropertyID)
  case tags
  /// Worked out, or made by a newer version.
  case none

  init(_ field: DatabaseField) { self.init(field.key, field.form, numberStyle: field.config.numberStyle) }

  init(_ key: FieldKey, _ form: DatabaseField.Form, numberStyle: NumberStyle = .plain) {
    switch form {
    case .title: self = .text(.title)
    case .tags: self = .tags
    case .unsupported: self = .none
    case .type(let type):
      guard case .property(let id) = key else {
        self = .none
        return
      }
      self =
        switch type {
        case .text: .text(.words)
        case .number: .text(.number(numberStyle))
        case .url: .text(.url)
        case .email: .text(.email)
        case .phone: .text(.phone)
        case .select, .status: .options(id, many: false)
        case .multiSelect: .options(id, many: true)
        case .date: .date
        case .checkbox: .check
        case .files: .files(id)
        case .relation: .relation(id)
        case .rollup, .formula, .createdTime, .editedTime: .none
        }
    }
  }
}

/// The text a cell is edited as, and what becomes of it.
nonisolated enum CellTyping {
  /// The words of a value as the owner would type them: a number without separators or a currency sign.
  static func text(of value: ComputedValue, as input: CellEditorKind.TextInput, locale: Locale) -> String {
    switch value {
    case .text(let words): words
    case .number(let number):
      if case .number(.percent) = input { plain(number * 100, locale: locale) + "%" } else { plain(number, locale: locale) }
    default: ""
    }
  }

  private static func plain(_ number: Decimal, locale: Locale) -> String {
    number.formatted(.number.grouping(.never).precision(.fractionLength(0...20)).locale(locale))
  }

  /// Whether the words say something the property can hold. Clearing always can.
  static func fits(_ text: String, as input: CellEditorKind.TextInput, locale: Locale) -> Bool {
    guard !text.allSatisfy(\.isWhitespace) else { return true }
    return switch input {
    case .title, .words: true
    case .number: CellConversion.number(in: text, locale: locale) != nil
    case .url: CellConversion.address(in: text) != nil
    case .email: CellConversion.email(in: text) != nil
    case .phone: CellConversion.phone(in: text) != nil
    }
  }

  /// A typed number as it is stored: in a property of percentages 25 means what 25% does.
  static func number(_ text: String, style: NumberStyle, locale: Locale) -> Decimal? {
    CellConversion.number(in: text, locale: locale).map { style == .percent && !text.contains("%") ? $0 / 100 : $0 }
  }

  /// Longer words, or several lines, need more room than a cell has.
  static func needsRoom(_ text: String) -> Bool { text.count > 80 || text.contains(where: \.isNewline) }

  /// The styled text with the owner's change made in it: what stayed the same keeps its styles, and what is new takes that of the words
  /// it replaces, or of what it follows.
  static func edited(_ old: RichText, to text: String) -> RichText {
    let (before, after) = (Array(old.plain), Array(text))
    guard before != after else { return old }
    var head = 0
    while head < before.count, head < after.count, before[head] == after[head] { head += 1 }
    var tail = 0
    while tail < before.count - head, tail < after.count - head, before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
    let start = String(before[..<head]).utf16.count
    let end = start + String(before[head..<(before.count - tail)]).utf16.count
    var style = old.style(at: end > start ? start + 1 : start)
    style.target = nil
    return old.replacing(start..<end, with: RichText(String(after[head..<(after.count - tail)]), style))
  }
}
