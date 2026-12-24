import Foundation
import ShadowCore
import ShadowStore

/// What of a page goes into a template made from it, beside the page itself and the databases shown in it.
public struct TemplateParts: OptionSet, Sendable {
  public let rawValue: Int

  public init(rawValue: Int) {
    self.rawValue = rawValue
  }

  public static let subpages = TemplateParts(rawValue: 1 << 0)
  /// The rows of its databases.
  public static let rows = TemplateParts(rawValue: 1 << 1)
}

/// Makes, changes and removes templates. A template's content is changed by editing its page, `TemplateRecord.root`, like any other page.
public struct TemplateWrites: Sendable {
  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Makes an empty template. One with a `database` makes rows for it. A database template starts with one table view, named `viewName`.
  @discardableResult
  public func create(
    _ variant: TemplateVariant, named name: String, icon: PageIcon? = nil, for database: PageID? = nil, viewName: String = "Table"
  ) async throws(FolioError) -> TemplateRecord {
    try await workspace.write { moment, transaction in
      let (id, root): (TemplateID, PageID) = (moment.newID(), moment.newID())
      var page = PageRecord(id: root, variant: variant == .database ? .database : .page, createdAt: moment.millis, place: PagePlace(.template(id), rank: .first))
      // The page made from a page template is named when it is made; the others show the template's own name.
      if variant != .page { page.title = TemplateFiller.line(name) }
      let table = ViewRecord(id: moment.newID(), database: root, name: viewName, layout: .table, rank: .first)
      let content = PageContent(page, database: variant == .database ? DatabaseContent(views: [table]) : nil)
      let template = try Self.record(id, variant, root, named: name, icon: icon, for: database, IndexReads(transaction))
      return try Self.write(template, ContentBundle(roots: [], pages: [root: content]), at: moment, in: &transaction)
    }
  }

  /// Makes a template from a page, a folder or a database, with copies of its content. A database's row becomes a template for that database's rows and keeps its
  /// values. Links to pages left out still lead to the originals; blocks that only showed a left-out subpage are left out too.
  @discardableResult
  public func create(from page: PageID, named name: String? = nil, including parts: TemplateParts = [.subpages]) async throws(FolioError) -> TemplateRecord {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      guard let source = try reads.page(page) else { throw FolioError.absent(page.ref) }
      let bundle = try reads.addingRowTemplates(to: TemplateSource.bundle(of: page, including: parts, reads))
      let database: PageID? = if case .database(let id) = source.place.container { id } else { nil }
      let variant: TemplateVariant = source.variant == .database ? .database : .page
      let ids = BundleIDs(renaming: bundle) { _ in moment.newUUID() }
      let copy = TemplateEngine.copy(bundle, at: moment.millis) { ids(PageID($0)).uuid }
      let template = try Self.record(moment.newID(), variant, ids(page), named: name ?? source.title, icon: source.icon, for: database, reads)
      return try Self.write(template, copy, at: moment, in: &transaction)
    }
  }

  /// Saves blocks of a page as a reusable block, in reading order, each with what is nested in it. A table row or a column brings the table or the columns it is part of.
  @discardableResult
  public func create(fromBlocks blocks: [BlockID], of page: PageID, named name: String, icon: PageIcon? = nil) async throws(FolioError) -> TemplateRecord {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      let branches = try reads.blocks(of: page).selection(blocks)
      guard !branches.isEmpty else { throw FolioError(.templateNothingSelected, "Page \(page) has none of the \(blocks.count) blocks.") }
      let (id, root): (TemplateID, PageID) = (moment.newID(), moment.newID())
      let record = PageRecord(id: page, createdAt: moment.millis, title: TemplateFiller.line(name), place: PagePlace(.template(id), rank: .first))
      let bundle = ContentBundle(roots: [page], pages: [page: PageContent(record, blocks: BlockTree(page, branches))])
      let copy = TemplateEngine.copy(bundle, at: moment.millis) { $0 == page.uuid ? root.uuid : moment.newUUID() }
      return try Self.write(try Self.record(id, .block, root, named: name, icon: icon, for: nil, reads), copy, at: moment, in: &transaction)
    }
  }

  /// Copies a template with its content and form, right after it. A rule that repeats is copied paused, so that nothing is made twice.
  @discardableResult
  public func duplicate(_ template: TemplateID, named name: String) async throws(FolioError) -> TemplateRecord {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      let content = try TemplateContent.load(template, in: reads)
      guard let variant = content.template.variant.known else { throw FolioError.templateUnsupported(template) }
      let root: PageID = moment.newID()
      let copy = TemplateEngine.copy(content.bundle, at: moment.millis) { $0 == content.template.root.uuid ? root.uuid : moment.newUUID() }
      let original = content.template
      var recurrence = original.recurrence
      recurrence?.isPaused = true
      let siblings = try reads.records(TemplateRecord.self, owner: original.indexOwner)
      let plan = RankPlan(inserting: 1, at: (siblings.firstIndex { $0.id == template } ?? siblings.count) + 1, in: siblings.map { ($0.id, $0.rank) })
      let record = TemplateRecord(
        id: moment.newID(), variant: variant, root: root, database: original.database, name: TemplateFiller.line(name), icon: original.icon, summary: original.summary,
        form: original.form, recurrence: recurrence, destination: original.destination, rank: plan.inserted[0])
      for (id, rank) in plan.shifted { try TemplateRecord.edit(id, in: &transaction) { $0.rank = rank } }
      return try Self.write(record, copy, at: moment, in: &transaction)
    }
  }

  /// Renames a template. The page of a reusable block, whose title shows only in the editor and in search, takes the same name.
  public func rename(_ template: TemplateID, to name: String) async throws(FolioError) {
    let name = TemplateFiller.line(name)
    try await workspace.write { _, transaction in
      guard let record = try TemplateRecord.read(template, in: transaction).live else { throw FolioError.absent(template.ref) }
      try TemplateRecord.edit(template, in: &transaction) { $0.name = name }
      guard record.variant == .block, try IndexReads(transaction).page(record.root) != nil else { return }
      try PageRecord.edit(record.root, in: &transaction) { $0.title = name }
    }
  }

  public func setIcon(_ icon: PageIcon?, of template: TemplateID) async throws(FolioError) { try await edit(template) { $0.icon = icon } }
  public func setSummary(_ summary: String, of template: TemplateID) async throws(FolioError) { try await edit(template) { $0.summary = summary } }

  /// Sets the questions. A template that repeats needs a default for each one that has to be answered.
  public func setForm(_ form: [FormField], of template: TemplateID) async throws(FolioError) {
    if let problem = TemplateForm.problems(in: form).first { throw .formProblem(problem) }
    try await edit(template) { (record: inout TemplateRecord) throws(FolioError) in
      record.form = form
      try record.checkRecurrence()
    }
  }

  /// Sets, pauses or, with nil, ends the days a template makes a page on by itself.
  public func setRecurrence(_ rule: RecurrenceRule?, of template: TemplateID) async throws(FolioError) {
    try await edit(template) { (record: inout TemplateRecord) throws(FolioError) in
      record.recurrence = rule
      try record.checkRecurrence()
    }
  }

  /// Sets where the pages a template makes by itself go: a page, a folder or a database. Nil is the template's own database or else the top of the workspace.
  public func setDestination(_ destination: PageID?, of template: TemplateID) async throws(FolioError) {
    try await edit(template) { (record: inout TemplateRecord, reads: IndexReads) throws(FolioError) in
      if let destination {
        let page = try PageBlocks.present(destination, reads)
        guard try reads.isLive(destination) else { throw FolioError.templateWrongPlace("\(destination) is a page of a template.") }
        if page.variant == .database, record.variant != .page { throw FolioError.templateWrongPlace("Only a page can be a row.") }
      }
      record.destination = destination
    }
  }

  /// Makes a page template one for the rows of a database, or one offered everywhere with nil. It goes to the end of the list it joins.
  public func setDatabase(_ database: PageID?, of template: TemplateID) async throws(FolioError) {
    try await edit(template) { (record: inout TemplateRecord, reads: IndexReads) throws(FolioError) in
      guard record.database != database else { return }
      try Self.check(record.variant.known, for: database, reads)
      record.database = database
      record.rank = try Self.lastRank(for: database, reads)
    }
  }

  /// Sets the template new rows of a database start from; nil makes them empty.
  public func setDefault(_ template: TemplateID?, forRowsOf database: PageID) async throws(FolioError) {
    try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      if let template {
        guard let record = try reads.template(template) else { throw FolioError.absent(template.ref) }
        guard record.database == database else { throw FolioError.templateWrongPlace("Template \(template) does not belong to database \(database).") }
      }
      guard try reads.page(database)?.variant.known == .database else { throw FolioError.absent(database.ref) }
      try PageRecord.edit(database, in: &transaction) { $0.layout.defaultTemplate = template }
    }
  }

  /// Puts a template right after another one of its list, or first with nil.
  public func move(_ template: TemplateID, after sibling: TemplateID?) async throws(FolioError) {
    try await workspace.write { _, transaction in
      let reads = IndexReads(transaction)
      guard let record = try reads.template(template) else { throw FolioError.absent(template.ref) }
      guard sibling != template else { return }
      let siblings = try reads.records(TemplateRecord.self, owner: record.indexOwner).filter { $0.id != template }
      let index = try sibling.map { sibling in
        guard let index = siblings.firstIndex(where: { $0.id == sibling }) else { throw FolioError.absent(sibling.ref) }
        return index + 1
      }
      let plan = RankPlan(inserting: 1, at: index ?? 0, in: siblings.map { ($0.id, $0.rank) })
      try TemplateRecord.edit(template, in: &transaction) { $0.rank = plan.inserted[0] }
      for (id, rank) in plan.shifted { try TemplateRecord.edit(id, in: &transaction) { $0.rank = rank } }
    }
  }

  private func edit(_ template: TemplateID, _ change: @Sendable (inout TemplateRecord) throws(FolioError) -> Void) async throws(FolioError) {
    try await edit(template) { (record: inout TemplateRecord, _: IndexReads) throws(FolioError) in try change(&record) }
  }

  private func edit(_ template: TemplateID, _ change: @Sendable (inout TemplateRecord, IndexReads) throws(FolioError) -> Void) async throws(FolioError) {
    try await workspace.write { _, transaction in
      guard try TemplateRecord.read(template, in: transaction).live != nil else { throw FolioError.absent(template.ref) }
      let reads = IndexReads(transaction)
      try TemplateRecord.edit(template, in: &transaction) { (record: inout TemplateRecord) throws(FolioError) in try change(&record, reads) }
    }
  }

  static func record(
    _ id: TemplateID, _ variant: TemplateVariant, _ root: PageID, named name: String, icon: PageIcon?, for database: PageID?, _ reads: IndexReads
  ) throws(FolioError) -> TemplateRecord {
    try check(variant, for: database, reads)
    return TemplateRecord(
      id: id, variant: variant, root: root, database: database, name: TemplateFiller.line(name), icon: icon, rank: try lastRank(for: database, reads))
  }

  /// Writes a template with its content, whose page `template.root` becomes the template's own.
  static func write(_ template: TemplateRecord, _ content: ContentBundle, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) -> TemplateRecord {
    var bundle = content
    bundle.pages[template.root]?.page.place = PagePlace(.template(template.id), rank: .first)
    bundle.templates.append(template)
    try BundleWriter.write(bundle, at: moment, in: &transaction)
    return template
  }

  private static func check(_ variant: TemplateVariant?, for database: PageID?, _ reads: IndexReads) throws(FolioError) {
    guard let database else { return }
    guard variant == .page else { throw .templateWrongPlace("Only a page can be a row.") }
    guard try PageBlocks.present(database, reads).variant == .database else { throw .templateWrongPlace("Page \(database) is no database.") }
  }

  static func lastRank(for database: PageID?, _ reads: IndexReads) throws(FolioError) -> Rank {
    let last = try reads.records(TemplateRecord.self, owner: database?.text ?? "").last?.rank
    guard let rank = Rank.between(last, nil) else { throw FolioError(.invalidRecord, "The list has no room for more templates.") }
    return rank
  }
}

extension TemplateRecord {
  /// A rule needs a kind of template that makes pages, a day to be due on, and a form that answers itself.
  func checkRecurrence() throws(FolioError) {
    guard let recurrence else { return }
    guard variant != .block else { throw FolioError(.recurrenceNotAllowed, "A reusable block makes no page of its own.") }
    guard recurrence.end.map({ $0 >= recurrence.start }) ?? true else { throw FolioError(.recurrenceNeverDue, "The rule ends before it starts.") }
    guard !recurrence.isPaused else { return }
    let context = TemplateContext(day: recurrence.start, minute: nil, madeAt: 0, language: .english)
    guard let problem = TemplateForm.problems(with: FormAnswers(), for: form, in: context).first else { return }
    throw FolioError(.recurrenceNeedsDefaults, "Question \(problem.index + 1), \"\(problem.key)\", has no usable default: \(problem.reason.rawValue)")
  }
}

extension BlockTree {
  /// The chosen blocks in reading order, one inside another only once, and never a part of a table or of columns on its own.
  func selection(_ ids: [BlockID]) -> [BlockBranch] {
    let whole = Set(
      ids.compactMap { id -> BlockID? in
        guard contains(id) else { return nil }
        var whole = id
        while self[whole]?.type.known?.requiredParent != nil, let parent = parent(of: whole) { whole = parent }
        return whole
      })
    return ordered.filter { id in whole.contains(id) && !ancestors(of: id).contains(where: whole.contains) }.compactMap(branch(of:))
  }
}

/// The content of a page that a template is made from.
enum TemplateSource {
  static func bundle(of root: PageID, including parts: TemplateParts, _ reads: IndexReads) throws(FolioError) -> ContentBundle {
    var bundle = ContentBundle(roots: [root])
    var queue = [root]
    while let id = queue.popLast() {
      guard bundle.pages[id] == nil else { continue }
      let level = try reads.bundle(of: [id], scope: .only)
      guard var content = level.pages[id] else { continue }
      let inside = try reads.pages(in: .page(id)).filter { $0.trashedAt == nil }
      let kept = parts.contains(.subpages) ? inside : shown(inside, in: content.blocks)
      let dropped = Set(inside.map(\.id)).subtracting(kept.map(\.id))
      for block in content.blocks.ordered where content.blocks[block]?.type.known == .pageLink && content.blocks[block]?.attributes.page.map(dropped.contains) ?? false {
        content.blocks.remove(block)
      }
      bundle.pages[id] = content
      bundle.tags.merge(level.tags) { first, _ in first }
      queue += kept.map(\.id)
      if parts.contains(.rows) { queue += try reads.pages(in: .database(id)).filter { $0.trashedAt == nil }.map(\.id) }
    }
    return bundle
  }

  /// The databases a page shows in its body, which are a part of it like its text.
  fileprivate static func shown(_ inside: [PageRecord], in blocks: BlockTree) -> [PageRecord] {
    let shown = Set(blocks.placed.values.filter { $0.block.type == .databaseView }.compactMap(\.block.attributes.page))
    return inside.filter { $0.variant == .database && shown.contains($0.id) }
  }
}

extension TemplateParts {
  /// The parts there are to choose about when a template is made of this page: those it, or anything that goes along with it, has.
  public static func offered(by root: PageID, in reads: IndexReads) throws(FolioError) -> TemplateParts {
    let parents = Set(try reads.pagesInside([root]).compactMap(\.container.parent))
    var offered = TemplateParts()
    var seen = Set<PageID>()
    var queue = [root]
    while offered != [.subpages, .rows], let id = queue.popLast() {
      guard parents.contains(id), seen.insert(id).inserted else { continue }
      let inside = try reads.pages(in: .page(id)).filter { $0.trashedAt == nil }
      let rows = try reads.pages(in: .database(id)).filter { $0.trashedAt == nil }
      if !rows.isEmpty { offered.insert(.rows) }
      if !inside.isEmpty, !offered.contains(.subpages), try TemplateSource.shown(inside, in: reads.blocks(of: id)).count < inside.count { offered.insert(.subpages) }
      queue += (inside + rows).map(\.id)
    }
    return offered
  }
}
