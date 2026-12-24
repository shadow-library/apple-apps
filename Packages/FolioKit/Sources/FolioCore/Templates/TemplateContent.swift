import Foundation

/// A template with everything it makes pages from, loaded once so that a preview can be made again with every answer that changes.
public struct TemplateContent: Sendable, Equatable {
  public let template: TemplateRecord
  /// The template's page with all that is in it, under the ids it has there. Databases in it bring the templates of their rows.
  public let bundle: ContentBundle
  /// The columns of the database whose rows the template makes, which its page's own cells belong to.
  let rowColumns: DatabaseContent?

  init(_ template: TemplateRecord, bundle: ContentBundle, rowColumns: DatabaseContent? = nil) {
    self.template = template
    self.bundle = bundle
    self.rowColumns = rowColumns
  }

  public static func load(_ id: TemplateID, in reads: IndexReads) throws(FolioError) -> TemplateContent {
    guard let template = try reads.template(id) else { throw .absent(id.ref) }
    return try load(template, in: reads)
  }

  static func load(_ template: TemplateRecord, in reads: IndexReads) throws(FolioError) -> TemplateContent {
    guard try reads.page(template.root) != nil else { throw .templateContentAbsent(template.id) }
    let bundle = try reads.addingRowTemplates(to: reads.bundle(of: [template.root]))
    let columns: DatabaseContent? = if let database = template.database { try reads.databaseContent(of: database) } else { nil }
    return TemplateContent(template, bundle: bundle, rowColumns: columns)
  }

  /// The template's pages, those that belong to the templates of a database inside it left out: they are filled in when a row is made, not now.
  var ownPages: [PageID] {
    let children = Dictionary(grouping: bundle.pages.values.filter { $0.page.place.container.parent != nil }) { $0.page.place.container.parent }
    var found = [template.root]
    var seen: Set<PageID> = [template.root]
    var index = 0
    while index < found.count {
      for child in (children[found[index]] ?? []).map(\.page.id).sorted() where seen.insert(child).inserted { found.append(child) }
      index += 1
    }
    return found
  }
}

extension IndexReads {
  /// Adds the row templates of every database in a bundle, with their pages, so that a copy of a database offers the same ones.
  func addingRowTemplates(to bundle: ContentBundle) throws(FolioError) -> ContentBundle {
    var bundle = bundle
    var databases = bundle.pages.values.filter { $0.database != nil }.map(\.page.id).sorted()
    while let database = databases.popLast() {
      for template in try records(TemplateRecord.self, owner: database.text) where template.variant.known != nil {
        guard bundle.pages[template.root] == nil, try page(template.root) != nil else { continue }
        let content = try self.bundle(of: [template.root])
        bundle.pages.merge(content.pages) { first, _ in first }
        bundle.tags.merge(content.tags) { first, _ in first }
        bundle.templates.append(template)
        databases += content.pages.values.filter { $0.database != nil }.map(\.page.id)
      }
    }
    return bundle
  }
}
