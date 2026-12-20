import Foundation
import ShadowCore

/// The JSON file expenses are imported from, version 1: `format`, `version` and `expenses`, each with a `date`, an `amount` and a `currency`, and perhaps a
/// `reference`, `category`, `merchant` and `note`. Members this version does not know are ignored; a change of meaning raises `version`.
public enum ExpenseImportFormat {
  public static let identifier = "com.shadow.apps.accrue.expenses"
  public static let version = 1
  public static let maximumBytes = 10_000_000
  public static let maximumExpenses = 10_000
  public static let maximumReferenceLength = 200
  public static let maximumMerchantLength = 200
  public static let maximumNoteLength = 1_000
  public static let earliestDate = LocalDate(daysSinceEpoch: 0) ?? .earliest
}

/// Why a whole file is refused.
public enum ExpenseImportError: ShadowError, Equatable {
  case tooLarge(maximumBytes: Int)
  case notJSON
  case wrongFormat
  case unsupportedVersion(Int?)
  case empty
  case tooMany(count: Int, maximum: Int)

  public var code: String {
    switch self {
    case .tooLarge: "accrue_import.too_large"
    case .notJSON: "accrue_import.not_json"
    case .wrongFormat: "accrue_import.wrong_format"
    case .unsupportedVersion: "accrue_import.unsupported_version"
    case .empty: "accrue_import.empty"
    case .tooMany: "accrue_import.too_many"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .tooLarge(let maximum): "The file is larger than \(maximum) bytes."
    case .notJSON: "The file is not valid JSON."
    case .wrongFormat: "The file is not a JSON object with \"format\": \"\(ExpenseImportFormat.identifier)\" and an \"expenses\" array."
    case .unsupportedVersion(let version): "The file has version \(version.map(String.init) ?? "none"), and this app reads version \(ExpenseImportFormat.version)."
    case .empty: "The file has no expenses."
    case .tooMany(let count, let maximum): "The file has \(count) expenses, more than the \(maximum) one file can hold."
    }
  }
}

/// One expense of the file, read and checked.
public struct ExpenseImportRow: Sendable, Hashable, Identifiable {
  /// The same for the same expense in every file, so importing it again finds the expense already there.
  public let id: UUID
  /// Its place in the file, from 1.
  public let position: Int
  public let date: LocalDate
  public let amountMinor: Int64
  public let currency: CurrencyCode
  /// As the file spells it.
  public let category: String?
  public let merchant: String?
  public let note: String?
}

public enum ExpenseImportMember: String, Sendable, Hashable, CodingKey, CaseIterable {
  case reference
  case date
  case amount
  case currency
  case category
  case merchant
  case note
}

/// Why one expense of the file cannot be imported.
public struct ExpenseImportProblem: Sendable, Hashable, Identifiable {
  public enum Reason: Sendable, Hashable {
    case notAnObject
    case missing(ExpenseImportMember)
    case wrongType(ExpenseImportMember)
    case tooLong(ExpenseImportMember, maximum: Int)
    case invalidDate(String)
    case dateInFuture(LocalDate)
    case dateTooEarly(LocalDate)
    case unknownCurrency(String)
    case amount(AmountInputRefusal)
    case repeatedReference(String)
  }

  /// The expense's place in the file, from 1.
  public let position: Int
  public let reason: Reason

  public var id: Int { position }
}

public struct ExpenseImportFile: Sendable, Hashable {
  public let rows: [ExpenseImportRow]
  public let problems: [ExpenseImportProblem]

  /// `today` is the account's day: an expense dated after it is a problem.
  public static func read(_ data: Data, today: LocalDate) throws(ExpenseImportError) -> ExpenseImportFile {
    guard data.count <= ExpenseImportFormat.maximumBytes else { throw .tooLarge(maximumBytes: ExpenseImportFormat.maximumBytes) }
    let entries = try entries(in: data)
    guard !entries.isEmpty else { throw .empty }
    guard entries.count <= ExpenseImportFormat.maximumExpenses else { throw .tooMany(count: entries.count, maximum: ExpenseImportFormat.maximumExpenses) }

    var reader = RowReader(today: today)
    var rows = [ExpenseImportRow]()
    var problems = [ExpenseImportProblem]()
    for (index, entry) in entries.enumerated() {
      do throws(RowRefusal) {
        rows.append(try reader.row(entry, position: index + 1))
      } catch {
        problems.append(ExpenseImportProblem(position: index + 1, reason: error.reason))
      }
    }
    return ExpenseImportFile(rows: rows, problems: problems)
  }

  private static func entries(in data: Data) throws(ExpenseImportError) -> [FileEntry] {
    let byteOrderMark = Data([0xEF, 0xBB, 0xBF])
    let json = data.starts(with: byteOrderMark) ? data.dropFirst(byteOrderMark.count) : data
    guard (try? JSONSerialization.jsonObject(with: json, options: .fragmentsAllowed)) != nil else { throw .notJSON }
    let decoder = JSONDecoder()
    guard let header = try? decoder.decode(FileHeader.self, from: json), header.format == ExpenseImportFormat.identifier else { throw .wrongFormat }
    guard header.version == ExpenseImportFormat.version else { throw .unsupportedVersion(header.version) }
    guard let body = try? decoder.decode(FileBody.self, from: json) else { throw .wrongFormat }
    return body.expenses
  }
}

private struct FileHeader: Decodable {
  let format: String?
  let version: Int?

  private enum Member: String, CodingKey {
    case format
    case version
  }

  init(from decoder: any Decoder) throws {
    let members = try decoder.container(keyedBy: Member.self)
    format = try? members.decode(String.self, forKey: .format)
    version = try? members.decode(Int.self, forKey: .version)
  }
}

private struct FileBody: Decodable {
  let expenses: [FileEntry]
}

/// One element of `expenses`, whatever it turns out to hold, so one bad expense never hides the others.
private struct FileEntry: Decodable {
  /// Nil for an element that is not an object.
  let members: [ExpenseImportMember: FileValue]?

  init(from decoder: any Decoder) throws {
    guard let container = try? decoder.container(keyedBy: ExpenseImportMember.self) else {
      members = nil
      return
    }
    var found = [ExpenseImportMember: FileValue]()
    for member in ExpenseImportMember.allCases where container.contains(member) { found[member] = try container.decode(FileValue.self, forKey: member) }
    members = found
  }
}

private enum FileValue: Decodable {
  case null
  case text(String)
  case number(Decimal)
  case other

  init(from decoder: any Decoder) throws {
    guard let value = try? decoder.singleValueContainer() else {
      self = .other
      return
    }
    if value.decodeNil() {
      self = .null
    } else if let text = try? value.decode(String.self) {
      self = .text(text)
    } else if (try? value.decode(Bool.self)) == nil, let number = try? value.decode(Decimal.self) {
      self = .number(number)
    } else {
      self = .other
    }
  }
}

private struct RowRefusal: Error {
  let reason: ExpenseImportProblem.Reason

  init(_ reason: ExpenseImportProblem.Reason) {
    self.reason = reason
  }
}

private struct RowReader {
  private static let idDomain = "com.shadow.library.accruecore.imported-expense"

  let today: LocalDate
  private var references = Set<String>()
  private var occurrences = [String: Int]()

  init(today: LocalDate) {
    self.today = today
  }

  mutating func row(_ entry: FileEntry, position: Int) throws(RowRefusal) -> ExpenseImportRow {
    guard let members = entry.members else { throw RowRefusal(.notAnObject) }
    let date = try date(members)
    let currency = try currency(members)
    let amount = try amount(members, currency: currency)
    let category = try text(.category, members, maximum: ExpenseImportFormat.maximumMerchantLength)
    let merchant = try text(.merchant, members, maximum: ExpenseImportFormat.maximumMerchantLength)
    let note = try text(.note, members, maximum: ExpenseImportFormat.maximumNoteLength, keepingLines: true)
    let reference = try text(.reference, members, maximum: ExpenseImportFormat.maximumReferenceLength)
    return ExpenseImportRow(
      id: try id(reference: reference, date: date, amountMinor: amount, currency: currency, merchant: merchant), position: position, date: date, amountMinor: amount,
      currency: currency, category: category, merchant: merchant, note: note)
  }

  /// Without a reference an expense is known by what it is, and by how many like it came before it in the file.
  private mutating func id(reference: String?, date: LocalDate, amountMinor: Int64, currency: CurrencyCode, merchant: String?) throws(RowRefusal) -> UUID {
    if let reference {
      guard references.insert("\(currency)|\(reference)").inserted else { throw RowRefusal(.repeatedReference(reference)) }
      return derivedID(Self.idDomain, "reference|\(currency)|\(reference)")
    }
    let content = "\(date)|\(amountMinor)|\(currency)|\(merchant ?? "")"
    let occurrence = occurrences[content, default: 0]
    occurrences[content] = occurrence + 1
    return derivedID(Self.idDomain, "content|\(occurrence)|\(content)")
  }

  private func date(_ members: [ExpenseImportMember: FileValue]) throws(RowRefusal) -> LocalDate {
    let text = try requiredText(.date, members)
    guard let date = LocalDate(isoString: text) else { throw RowRefusal(.invalidDate(String(text.prefix(40)))) }
    guard date >= ExpenseImportFormat.earliestDate else { throw RowRefusal(.dateTooEarly(date)) }
    guard date <= today else { throw RowRefusal(.dateInFuture(date)) }
    return date
  }

  private func currency(_ members: [ExpenseImportMember: FileValue]) throws(RowRefusal) -> CurrencyCode {
    let text = try requiredText(.currency, members)
    guard let currency = CurrencyCode(text.uppercased()), ISO4217.exponents[currency.code] != nil else { throw RowRefusal(.unknownCurrency(String(text.prefix(40)))) }
    return currency
  }

  private func amount(_ members: [ExpenseImportMember: FileValue], currency: CurrencyCode) throws(RowRefusal) -> Int64 {
    let text: String
    switch members[.amount] ?? .null {
    case .text(let written): text = written
    case .number(let number): text = "\(number)"
    case .null: throw RowRefusal(.missing(.amount))
    case .other: throw RowRefusal(.wrongType(.amount))
    }
    do throws(AmountInputRefusal) {
      return try AmountInput.boundedMinorUnits(text, currency: currency, format: .plain)
    } catch {
      throw RowRefusal(.amount(error))
    }
  }

  private func requiredText(_ member: ExpenseImportMember, _ members: [ExpenseImportMember: FileValue]) throws(RowRefusal) -> String {
    guard let text = try text(member, members, maximum: .max) else { throw RowRefusal(.missing(member)) }
    return text
  }

  private func text(_ member: ExpenseImportMember, _ members: [ExpenseImportMember: FileValue], maximum: Int, keepingLines: Bool = false) throws(RowRefusal) -> String? {
    switch members[member] ?? .null {
    case .null: return nil
    case .number, .other: throw RowRefusal(.wrongType(member))
    case .text(let written):
      let text = Self.cleaned(written, keepingLines: keepingLines)
      guard text.count <= maximum else { throw RowRefusal(.tooLong(member, maximum: maximum)) }
      return text.isEmpty ? nil : text
    }
  }

  /// Control characters, and the format characters that can hide or reorder text, are left out; joiners stay, since scripts and emoji need them.
  private static func cleaned(_ text: String, keepingLines: Bool) -> String {
    let joiners: Set<Unicode.Scalar> = ["\u{200C}", "\u{200D}"]
    var kept = String.UnicodeScalarView()
    for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
      if scalar == "\n" || scalar == "\r" || scalar == "\t" {
        kept.append(keepingLines && scalar != "\t" ? "\n" : " ")
      } else if joiners.contains(scalar) || (scalar.properties.generalCategory != .control && scalar.properties.generalCategory != .format) {
        kept.append(scalar)
      }
    }
    return String(kept).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
