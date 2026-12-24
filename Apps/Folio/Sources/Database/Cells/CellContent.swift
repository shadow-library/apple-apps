import FolioCore
import Foundation

/// What a cell draws, decided once from the value and the property it belongs to.
nonisolated enum CellContent: Equatable {
  case nothing, unsupported
  case problem(String)
  case check(Bool)
  case words(String)
  case number(Decimal)
  case date(DateValue)
  /// Words of an address; the link is nil where it is not safe to open.
  case link(String, URL?)
  case options([OptionID])
  case pages([PageID])
  case tags([TagID])
  case files([FileReference])
  case list([ComputedValue])

  init(_ value: ComputedValue, field: DatabaseField) { self.init(value, form: field.form) }

  init(_ value: ComputedValue, form: DatabaseField.Form) {
    if case .unsupported = form {
      self = .unsupported
      return
    }
    switch value {
    case .empty: self = form.type == .checkbox ? .check(false) : .nothing
    case .unsupported: self = .unsupported
    case .error(let code): self = .problem(code)
    case .flag(let flag): self = .check(flag)
    case .number(let number): self = .number(number)
    case .date(let date): self = .date(date)
    case .options(let ids): self = ids.isEmpty ? .nothing : .options(ids)
    case .pages(let ids): self = ids.isEmpty ? .nothing : .pages(ids)
    case .tags(let ids): self = ids.isEmpty ? .nothing : .tags(ids)
    case .files(let files): self = files.isEmpty ? .nothing : .files(files)
    case .list(let values): self = Self.joined(values)
    case .text(let words):
      switch form.type {
      case .url: self = .link(CellLink.shortened(words), CellLink.web(words))
      case .email: self = .link(words, CellLink.email(words))
      case .phone: self = .link(words, CellLink.phone(words))
      default: self = words.isEmpty ? .nothing : .words(words)
      }
    }
  }

  /// Whether a panel makes links of it.
  var opensSomething: Bool {
    switch self {
    case .link(_, let url): url != nil
    case .pages, .files: true
    default: false
    }
  }

  /// A rollup that shows the choices, links or files of several rows shows them as one set, not as a list in a list.
  private static func joined(_ values: [ComputedValue]) -> CellContent {
    let values = values.filter { !$0.isEmpty }
    guard let first = values.first else { return .nothing }
    func all<Item>(_ items: (ComputedValue) -> [Item]?) -> [Item]? {
      let found = values.map(items)
      return found.contains { $0 == nil } ? nil : found.flatMap { $0 ?? [] }
    }
    let set: CellContent? =
      switch first {
      case .options: all { if case .options(let ids) = $0 { ids } else { nil } }.map { .options($0.uniqued()) }
      case .pages: all { if case .pages(let ids) = $0 { ids } else { nil } }.map { .pages($0.uniqued()) }
      case .tags: all { if case .tags(let ids) = $0 { ids } else { nil } }.map { .tags($0.uniqued()) }
      case .files: all { if case .files(let files) = $0 { files } else { nil } }.map { .files($0.uniqued()) }
      default: nil
      }
    return set ?? .list(values)
  }
}

nonisolated extension Array where Element: Hashable {
  fileprivate func uniqued() -> [Element] {
    var seen = Set<Element>()
    return filter { seen.insert($0).inserted }
  }
}

/// Addresses that may be opened, and how they are written in a cell.
nonisolated enum CellLink {
  static func web(_ text: String) -> URL? {
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return nil }
    switch scheme {
    case "http", "https": return url.host()?.isEmpty == false ? url : nil
    case "mailto": return url
    default: return nil
    }
  }

  static func email(_ text: String) -> URL? {
    let address = text.trimmingCharacters(in: .whitespaces)
    guard address.split(separator: "@").count == 2, !address.contains(where: \.isWhitespace) else { return nil }
    return address.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed.union(["@"])).flatMap { URL(string: "mailto:\($0)") }
  }

  /// Only what can be dialled goes into the address.
  static func phone(_ text: String) -> URL? {
    let number = text.filter { ("0"..."9").contains($0) || "+*,".contains($0) }
    return number.contains { ("0"..."9").contains($0) } ? URL(string: "tel:\(number)") : nil
  }

  /// Without what every web address begins with.
  static func shortened(_ text: String) -> String {
    var words = Substring(text)
    for start in ["https://", "http://"] where words.lowercased().hasPrefix(start) { words = words.dropFirst(start.count) }
    if words.lowercased().hasPrefix("www.") { words = words.dropFirst(4) }
    if words.hasSuffix("/"), words.dropLast().contains("/") == false { words = words.dropLast() }
    return words.isEmpty ? text : String(words)
  }
}
