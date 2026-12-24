import FolioCore
import Foundation

/// What was chosen to be exported, as far as it decides what can be asked.
nonisolated struct ExportSubject: Equatable, Sendable {
  enum Subpages: Sendable {
    case none
    /// There are some, and the owner says whether they come along.
    case asked
    /// A folder is nothing without what is in it.
    case always
  }

  /// Empty for the whole workspace.
  let pages: [PageID]
  let title: String
  var isWorkspace = false
  /// The chosen page, when it is one database.
  var database: PageID?
  var subpages = Subpages.none
  /// The databases of chosen rows that are not chosen themselves, so that the rows would go without their values.
  var databasesOfRows: [PageID] = []

  static func read(_ request: ExportRequest, in workspace: FolioWorkspace) async throws(FolioError) -> ExportSubject {
    try await workspace.read { reads in
      switch request {
      case .workspace: ExportSubject(pages: [], title: PageWords.workspace(try reads.settings()), isWorkspace: true)
      case .pages(let ids): try read(ids, in: reads)
      case .print(let id): try read([id], in: reads)
      }
    }
  }

  private static func read(_ ids: [PageID], in reads: IndexReads) throws -> ExportSubject {
    let pages = try ids.compactMap { try reads.page($0) }
    guard let first = pages.first else {
      if let id = ids.first { throw FolioError.absent(id.ref) }
      return ExportSubject(pages: [], title: "")
    }
    let chosen = Set(pages.map(\.id))
    var subject = ExportSubject(
      pages: pages.map(\.id), title: pages.count == 1 ? PageWords.title(first.title) : String(localized: "\(pages.count) pages", table: "Transfer"))
    if pages.count == 1, first.variant == .database { subject.database = first.id }
    var seen = Set<PageID>()
    for page in pages {
      if case .database(let database) = page.place.container, !chosen.contains(database), seen.insert(database).inserted { subject.databasesOfRows.append(database) }
      if page.variant == .folder {
        subject.subpages = .always
      } else if subject.subpages == .none, page.variant != .database, try reads.pages(in: .page(page.id)).contains(where: { $0.trashedAt == nil }) {
        subject.subpages = .asked
      }
    }
    return subject
  }
}
