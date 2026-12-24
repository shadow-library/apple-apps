import Foundation

/// What the front matter of a note says about it. Whatever has no place in a page is given back, to be shown in a small table at its top.
struct PageHead {
  private static let created: Set<String> = ["created", "createdat", "createdtime", "creationdate", "datecreated", "date"]
  private static let edited: Set<String> = [
    "edited", "editedat", "updated", "updatedat", "modified", "modifiedat", "lastmodified", "lastmod", "lastupdated", "datemodified", "dateupdated",
  ]
  private static let summaries: Set<String> = ["summary", "description", "excerpt"]
  private static let covers: Set<String> = ["cover", "banner", "coverimage"]

  private(set) var title: String?
  private(set) var icon: PageIcon?
  private(set) var cover: PageCover?
  private(set) var summary: String?
  private(set) var tags: [String]?
  private(set) var createdAt: Int64?
  private(set) var editedAt: Int64?
  private(set) var others = [MarkupField]()

  /// The app's `own` files have every tag on a line of its own, with whatever signs are in it.
  init(_ fields: [MarkupField], isOwn: Bool, zone: TimeZone, file: (String) -> FileReference?) {
    // A note with both has the day it is about in `date`.
    let hasCreated = fields.contains { Self.key($0.name) != "date" && Self.created.contains(Self.key($0.name)) }
    for field in fields where !take(field, Self.key(field.name), hasCreated: hasCreated, isOwn: isOwn, zone, file) { others.append(field) }
  }

  private mutating func take(_ field: MarkupField, _ key: String, hasCreated: Bool, isOwn: Bool, _ zone: TimeZone, _ file: (String) -> FileReference?) -> Bool {
    let text = field.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if key == "tags" || key == "tag" {
      tags = (tags ?? []) + (isOwn ? field.values : Self.tags(field))
      return true
    }
    // An entry without a value says nothing.
    guard !text.isEmpty else { return true }
    if key == "title", title == nil {
      title = text
    } else if key == "icon", icon == nil {
      if text.count <= 2, text.first?.isEmoji ?? false { icon = .emoji(text) } else if let picture = Self.picture(text, file) { icon = .image(picture.blob) } else { return false }
    } else if Self.covers.contains(key), cover == nil {
      guard let picture = Self.picture(text, file) else { return false }
      cover = .image(picture, offset: 500)
    } else if Self.summaries.contains(key), summary == nil {
      summary = text
    } else if Self.created.contains(key), createdAt == nil, !(key == "date" && hasCreated) {
      guard let millis = Self.instant(text, zone) else { return false }
      createdAt = millis
    } else if Self.edited.contains(key), editedAt == nil {
      guard let millis = Self.instant(text, zone) else { return false }
      editedAt = millis
    } else {
      return false
    }
    return true
  }

  /// The names the columns of a database go by in the front matter of its rows, in lowercase, each once and none that a page has of its own.
  static func keys(of columns: [String]) -> [String] {
    var taken: Set<String> = ["title", "icon", "tags", "created", "edited", "summary"]
    return columns.map { column in
      let name = column.split(whereSeparator: \.isNewline).joined(separator: " ")
      var key = name.lowercased()
      var number = 1
      while key.allSatisfy(\.isWhitespace) || !taken.insert(key).inserted {
        number += 1
        key = name.lowercased() + " \(number)"
      }
      return key
    }
  }

  private static func key(_ name: String) -> String { name.lowercased().filter { $0 != " " && $0 != "_" && $0 != "-" } }

  /// A list, or one text with commas between the tags or, where each begins with a number sign or none has a comma, spaces.
  private static func tags(_ field: MarkupField) -> [String] {
    field.values.flatMap { value -> [String] in
      if field.values.count > 1 { return [value] }
      return value.contains(",") ? value.split(separator: ",").map(String.init) : value.split(whereSeparator: \.isWhitespace).map(String.init)
    }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
  }

  private static func picture(_ text: String, _ file: (String) -> FileReference?) -> FileReference? {
    var address = text
    if address.hasPrefix("!") { address.removeFirst() }
    if address.hasPrefix("[["), address.hasSuffix("]]") { address = String(address.dropFirst(2).dropLast(2)) }
    guard !address.isEmpty, MarkupAddress.scheme(of: address) == nil, let file = file(address), FileType.isImage(file.type) else { return nil }
    return file
  }

  static func instant(_ text: String, _ zone: TimeZone) -> Int64? {
    guard let value = WrittenDate.value(of: text, zone: zone) else { return nil }
    return value.start.millis(minute: value.startMinute ?? 0, in: zone)
  }
}

extension CivilDate {
  func millis(minute: Int, in zone: TimeZone) -> Int64 { Int64((date(minute: minute, in: zone).timeIntervalSince1970 * 1000).rounded(.down)) }
}
