import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Names compared the way the owner reads them: letter case, accents and width make no difference.
enum TagName {
  static let maximumLength = 100
  private static let domain = FolioCore.identifier + ".tag"

  static func folded(_ name: String) -> String { SearchFolding.folded(name) }

  /// One line without spaces around it or a number sign in front.
  static func valid(_ text: String) throws(FolioError) -> String {
    var name = PageTitle.oneLine(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    while name.hasPrefix("#") { name = String(name.dropFirst()).trimmingCharacters(in: .whitespaces) }
    guard !name.isEmpty else { throw FolioError(.tagNameEmpty, "A tag needs a name.") }
    guard name.count <= maximumLength else { throw FolioError(.tagNameLong, "A tag's name has at most \(maximumLength) characters.") }
    return name
  }

  /// The id a new tag of this name gets, so that two devices that both make it end up with one tag.
  static func id(for name: String) -> TagID { TagID(derivedID(domain, folded(name))) }
}

/// A tag that was deleted, with the pages it was on.
public struct DeletedTag: Sendable, Equatable {
  public let tag: TagRecord
  let links: [PageTagRecord]

  public var pageCount: Int { links.count }
}

public struct TagWrites: Sendable {
  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// The tag of this name: the one the workspace has, whatever its letter case and accents, or a new one.
  @discardableResult
  public func create(_ name: String, color: FolioColor = .gray) async throws(FolioError) -> TagID {
    try await workspace.write { moment, transaction in
      let name = try TagName.valid(name)
      let folded = TagName.folded(name)
      if let known = try IndexReads(transaction).tags().filter({ TagName.folded($0.name) == folded }).map(\.id).min() { return known }
      var id = TagName.id(for: name)
      switch try TagRecord.read(id, in: transaction) {
      case .absent: break
      case .readable(let entry) where entry.isRemoved: break
      // The id belongs to a tag that was renamed since, or is spent.
      case .readable, .purged, .unreadable: id = moment.newID()
      }
      try TagRecord(id: id, name: name, color: color).put(in: &transaction)
      return id
    }
  }

  /// Throws `tagNameTaken` when another tag has the name; `merge` makes one of the two.
  public func rename(_ tag: TagID, to name: String) async throws(FolioError) {
    try await workspace.write { _, transaction in
      let name = try TagName.valid(name)
      let folded = TagName.folded(name)
      guard try !IndexReads(transaction).tags().contains(where: { $0.id != tag && TagName.folded($0.name) == folded }) else {
        throw FolioError(.tagNameTaken, "Another tag has this name.")
      }
      _ = try Self.live(tag, in: transaction)
      try TagRecord.edit(tag, in: &transaction) { $0.name = name }
    }
  }

  public func setColor(_ color: FolioColor, of tag: TagID) async throws(FolioError) {
    try await workspace.write { _, transaction in
      _ = try Self.live(tag, in: transaction)
      try TagRecord.edit(tag, in: &transaction) { $0.color = color }
    }
  }

  /// Gives every page with one tag the other instead, in the filters of views too, and removes the first.
  public func merge(_ tag: TagID, into other: TagID) async throws(FolioError) {
    guard tag != other else { return }
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      _ = try Self.live(tag, in: transaction)
      _ = try Self.live(other, in: transaction)
      let tagged = Set(try reads.pageTags(with: other).map(\.page))
      for link in try reads.pageTags(with: tag) {
        if !tagged.contains(link.page) { try PageTagRecord(page: link.page, tag: other, addedAt: link.addedAt).put(in: &transaction) }
        try PageTagRecord.remove(link.ref, in: &transaction)
      }
      for view in try reads.fetch(ViewRecord.self, "WHERE instr(members, ?) > 0", [tag.text]) {
        try ViewRecord.edit(view.id, in: &transaction) { record in
          record.filter = record.filter?.replacing(tag, with: other)
          if let hidden = record.grouping?.hidden, hidden.contains(tag.text) { record.grouping?.hidden = hidden.filter { $0 != tag.text } }
        }
      }
      try TagRecord.remove(tag, in: &transaction)
    }
  }

  /// Takes the tag off every page and removes it. Hand the result to `restore` for Undo; nil when the tag is gone already.
  @discardableResult
  public func delete(_ tag: TagID) async throws(FolioError) -> DeletedTag? {
    try await workspace.write { _, transaction in
      guard let record = try TagRecord.read(tag, in: transaction).live else { return nil }
      let links = try IndexReads(transaction).pageTags(with: tag)
      for link in links { try PageTagRecord.remove(link.ref, in: &transaction) }
      try TagRecord.remove(tag, in: &transaction)
      return DeletedTag(tag: record, links: links)
    }
  }

  /// Brings a deleted tag back to the pages it was on that are still there. Throws `tagNameTaken` when another tag has taken its name since.
  public func restore(_ deleted: DeletedTag) async throws(FolioError) {
    try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      let folded = TagName.folded(deleted.tag.name)
      guard try !reads.tags().contains(where: { $0.id != deleted.tag.id && TagName.folded($0.name) == folded }) else {
        throw FolioError(.tagNameTaken, "Another tag has this name.")
      }
      try deleted.tag.put(in: &transaction)
      let present = Set(try reads.stubs(of: deleted.links.map(\.page)).map(\.id))
      for link in deleted.links where present.contains(link.page) { try link.put(in: &transaction) }
    }
  }

  /// Deletes tags that something which was given up had made, once its pages are gone for good. One that a page has by now, the trash included, is in use and stays.
  public func deleteUnused(_ tags: [TagID]) async throws(FolioError) {
    guard !tags.isEmpty else { return }
    try await workspace.write { _, transaction in
      for tag in tags where try IndexReads(transaction).pageTags(with: tag).isEmpty {
        guard try TagRecord.read(tag, in: transaction).live != nil else { continue }
        try TagRecord.remove(tag, in: &transaction)
      }
    }
  }

  /// Makes these the page's tags, new ones in the order given. Only what differs is written, so a tag another device adds meanwhile stays.
  public func setTags(_ tags: [TagID], of page: PageID) async throws(FolioError) {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      let current = try reads.pageTags(of: page).map(\.tag)
      var seen = Set<TagID>()
      let wanted = try tags.filter { tag in try seen.insert(tag).inserted && TagRecord.read(tag, in: transaction).live != nil }
      try Self.change(page, adding: wanted.filter { !current.contains($0) }, removing: current.filter { !wanted.contains($0) }, moment, &transaction)
    }
  }

  public func add(_ tag: TagID, to pages: [PageID]) async throws(FolioError) {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      _ = try Self.live(tag, in: transaction)
      for page in Set(try reads.stubs(of: pages).map(\.id)).sorted() where try !reads.pageTags(of: page).contains(where: { $0.tag == tag }) {
        try Self.change(page, adding: [tag], removing: [], moment, &transaction)
      }
    }
  }

  public func remove(_ tag: TagID, from pages: [PageID]) async throws(FolioError) {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      for page in Set(try reads.stubs(of: pages).map(\.id)).sorted() where try reads.pageTags(of: page).contains(where: { $0.tag == tag }) {
        try Self.change(page, adding: [], removing: [tag], moment, &transaction)
      }
    }
  }

  private static func live(_ tag: TagID, in transaction: borrowing WriteTransaction) throws(FolioError) -> TagRecord {
    guard let record = try TagRecord.read(tag, in: transaction).live else { throw .absent(tag.ref) }
    return record
  }

  private static func change(
    _ page: PageID, adding: [TagID], removing: [TagID], _ moment: EditMoment, _ transaction: inout WriteTransaction
  ) throws(FolioError) {
    guard !adding.isEmpty || !removing.isEmpty else { return }
    try PageRecord.edit(page, in: &transaction) { $0.touch(at: moment.millis) }
    // A page lists its tags by when they were added, so each comes a millisecond after the one before it.
    for (step, tag) in adding.enumerated() { try PageTagRecord(page: page, tag: tag, addedAt: moment.millis + Int64(step)).put(in: &transaction) }
    for tag in removing { try PageTagRecord.remove(FolioKey.pageTag(page, tag).ref, in: &transaction) }
  }
}

extension FilterNode {
  fileprivate func replacing(_ tag: TagID, with other: TagID) -> FilterNode {
    switch self {
    case .all(let nodes): return .all(nodes.map { $0.replacing(tag, with: other) })
    case .any(let nodes): return .any(nodes.map { $0.replacing(tag, with: other) })
    case .unknown(let json): return .unknown(json.mappingStrings { $0 == tag.text ? other.text : $0 })
    case .condition(var condition):
      guard case .tags(let tags) = condition.operand, tags.contains(tag) else { return self }
      var seen = Set<TagID>()
      condition.operand = .tags(tags.map { $0 == tag ? other : $0 }.filter { seen.insert($0).inserted })
      return .condition(condition)
    }
  }
}
