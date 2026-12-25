import Foundation
import ShadowCore
import ShadowSync

public struct ExportResult: Sendable, Equatable {
  public struct Counts: Sendable, Hashable {
    /// Pages and folders, rows not among them.
    public var pages = 0
    public var databases = 0
    public var rows = 0
    public var attachments = 0
  }

  public let url: URL
  public let bytes: Int
  public let counts: Counts
  /// Attachments that are neither on this device nor to be had from elsewhere. The files name them without a link.
  public let missing: [MissingAttachment]
  /// What the format has no place for, in the order of `ExportWarning.Code`.
  public let warnings: [ExportWarning]
}

/// What an export would hold, for a sheet that offers one.
public struct ExportOverview: Sendable, Equatable {
  public let counts: ExportResult.Counts
  public let attachmentBytes: Int
  /// Attachments that have to be fetched first.
  public let distantAttachments: Int
}

/// Writes pages and databases to files other programs read. Every format says what it leaves out, and nothing is written into the workspace.
public struct Exporter: Sendable {
  private let workspace: FolioWorkspace
  let context: DatabaseContext
  let words: ExportWords

  /// The context works out formulas and says in which language and time zone numbers and times are written.
  public init(_ workspace: FolioWorkspace, context: DatabaseContext, words: ExportWords) {
    self.workspace = workspace
    self.context = context
    self.words = words
  }

  /// Writes one file into the folder, named after what it holds: the page or the table itself when there is nothing else, otherwise a zip archive. An attachment that is
  /// not on this device is asked for from `source`. After an error or a cancellation nothing is left in the folder.
  @concurrent
  public func export(
    _ scope: ExportScope, as format: ExportFormat, options: ExportOptions = ExportOptions(), to folder: URL, fetching source: AttachmentSource?,
    progress: @escaping ExportProgressHandler = { _ in }
  ) async throws(FolioError) -> ExportResult {
    let marker = (workspace.moment().newID() as PageID).text
    return try await BackupWork.run {
      let content = try await load(scope, options, progress)
      let job = ExportJob(
        content: content, title: content.title(scope, words), words: words, context: context, options: options, blobs: workspace.blobs, now: workspace.moment().now)
      return try await job.write(format, to: folder, marker, source, progress)
    }
  }

  /// Everything the app draws a PDF from. The pictures it names are got with `pictures(of:fetching:progress:)`.
  @concurrent
  public func printDocument(
    _ scope: ExportScope, options: ExportOptions = ExportOptions(), progress: @escaping ExportProgressHandler = { _ in }
  ) async throws(FolioError) -> PrintDocument {
    try await BackupWork.run {
      let content = try await load(scope, options, progress)
      return try PrintBuilder.document(content, title: content.title(scope, words), words: words, context: context, options: options)
    }
  }

  /// Where the pictures of a document are on this device, those that had to be fetched first among them.
  @concurrent
  public func pictures(
    of document: PrintDocument, fetching source: AttachmentSource?, progress: @escaping ExportProgressHandler = { _ in }
  ) async throws(FolioError) -> PrintPictures {
    try await BackupWork.run {
      var finder = AttachmentFinder(source)
      var urls = [BlobID: URL]()
      var missing = [MissingAttachment]()
      for (index, file) in document.pictures.enumerated() {
        try Task.checkCancellation()
        var url = try await workspace.localURL(of: file.blob)
        if url == nil { url = try await finder.url(of: file.blob) }
        if let url { urls[file.blob] = url } else { missing.append(MissingAttachment(id: file.blob, name: file.name)) }
        progress(ExportProgress(.attachments, index + 1, of: document.pictures.count))
      }
      return PrintPictures(urls: urls, missing: missing)
    }
  }

  @concurrent
  public func overview(of scope: ExportScope) async throws(FolioError) -> ExportOverview {
    try await BackupWork.run {
      let content = try await load(scope, ExportOptions()) { _ in }
      let files = content.files(for: .markdown, hasProperties: true)
      var distant = 0
      for file in files.wanted where try await workspace.localURL(of: file.blob) == nil { distant += 1 }
      var counts = content.counts
      counts.attachments = files.wanted.count
      return ExportOverview(counts: counts, attachmentBytes: files.wantedBytes, distantAttachments: distant)
    }
  }

  private func load(_ scope: ExportScope, _ options: ExportOptions, _ progress: @escaping ExportProgressHandler) async throws -> ExportContent {
    let context = context
    return try await workspace.read { reads in try ExportContent(scope, options: options, context: context, in: reads, progress) }
  }
}

extension ExportContent {
  var counts: ExportResult.Counts {
    var counts = ExportResult.Counts()
    for page in pages.values {
      if case .database(let database) = page.record.place.container, tables[database] != nil || distantTables[database] != nil {
        counts.rows += 1
      } else if page.variant == .database {
        counts.databases += 1
      } else {
        counts.pages += 1
      }
    }
    return counts
  }

  /// The attachments a format has a place for, in the order the pages name them, icons and covers that only the records of a Markdown export name among them.
  func files(for medium: ExportReach.Medium, hasProperties: Bool) -> ExportFiles {
    var files = ExportFiles()
    for id in order {
      guard let page = pages[id] else { continue }
      if hasProperties {
        files.want(icon: page.record.icon)
        if case .image(let file, _) = page.record.cover { files.want(file) }
        if medium == .markdown { for view in tables[id]?.database.views ?? [] { files.want(icon: view.options.icon) } }
      }
      shown(on: id).branches.visit { block in
        switch block.type.known {
        case .image: if let file = block.attributes.file { files.want(file) }
        case .file: if medium != .print, let file = block.attributes.file { files.want(file) }
        case .callout: if medium != .markdown || hasProperties { files.want(icon: block.attributes.icon) }
        default: break
        }
      }
      // The table of a database shows the files of all its rows; those of a row by itself stand with its other values.
      guard medium != .print, hasProperties || page.record.place.container.parent.map({ tables[$0] != nil }) ?? false else { continue }
      let cells = (table(of: id)?.cells[id] ?? [:]).merging(medium == .markdown ? spare[id] ?? [:] : [:]) { own, _ in own }
      for (_, value) in cells.sorted(by: { $0.key < $1.key }) { if case .files(let named) = value { for file in named { files.want(file) } } }
    }
    return files
  }
}

/// One export under way.
private struct ExportJob: Sendable {
  let content: ExportContent
  let title: String
  let words: ExportWords
  let context: DatabaseContext
  let options: ExportOptions
  let blobs: VaultBlobs?
  let now: Date

  private var stamp: ZipTime { ZipTime(now, in: context.zone) }

  private func stamp(_ page: ExportPage) -> ZipTime { ZipTime(Date(timeIntervalSince1970: Double(page.record.editedAt) / 1000), in: context.zone) }

  func write(_ format: ExportFormat, to folder: URL, _ marker: String, _ source: AttachmentSource?, _ progress: @escaping ExportProgressHandler) async throws -> ExportResult {
    let medium: ExportReach.Medium = format == .markdown ? .markdown : .html
    let named = content.files(for: medium, hasProperties: options.includesProperties)
    let wanted = named.wanted
    let hasFiles = format != .csv && options.includesAttachments && !wanted.isEmpty
    let isSingle: Bool
    switch format {
    case .markdown, .html:
      let only = content.order.count == 1 ? content.pages[content.order[0]]?.variant : nil
      isSingle = !hasFiles && (only == .page || (format == .html && only != nil))
    case .csv:
      guard !content.tables.isEmpty else { throw FolioError.exportNoDatabase }
      isSingle = content.tables.count == 1
    }
    if hasFiles, named.wantedBytes > ZipLimits.standard.bytes {
      throw FolioError(.backupTooLarge, "The attachments are larger than an archive can be.")
    }

    var output = try ExportOutput(in: folder, marker: marker, isArchive: !isSingle)
    do {
      var report = ExportReport()
      if !hasFiles { report.add(.attachmentsLeftOut, wanted.count) }
      report.add(.templatesLeftOut, content.templates)
      report.add(.trashLeftOut, content.trashed)
      var files = ExportFiles()
      if hasFiles { files = try await addFiles(wanted, to: &output, source, progress) }
      let kept: Set<ExportWarning.Code>
      switch format {
      case .markdown: kept = try addMarkdown(files, to: &output, isSingle: isSingle, &report, progress)
      case .html: kept = try addSite(files, to: &output, isSingle: isSingle, &report, progress)
      case .csv: kept = try addTables(to: &output, &report, progress)
      }
      try Task.checkCancellation()
      let ending = isSingle ? [.markdown: "md", .html: "html", .csv: "csv"][format] ?? "" : "zip"
      let name = isSingle ? content.pages[content.tables.keys.first ?? content.order[0]]?.record.title ?? "" : title
      let (url, bytes) = try output.finish(ExportPaths.stem(name, words), extension: ending, fallback: words.untitled)
      var counts = content.counts
      if format == .csv { counts.pages = 0 }
      counts.attachments = files.references.count
      return ExportResult(url: url, bytes: bytes, counts: counts, missing: files.missing, warnings: report.warnings(in: content, kept: kept))
    } catch {
      output.discard()
      throw error
    }
  }

  /// Attachments come first, since the pages have to know which of them there are.
  private func addFiles(
    _ wanted: [FileReference], to output: inout ExportOutput, _ source: AttachmentSource?, _ progress: @escaping ExportProgressHandler
  ) async throws -> ExportFiles {
    var files = ExportFiles()
    var finder = AttachmentFinder(source)
    for (index, file) in wanted.enumerated() {
      try Task.checkCancellation()
      if let data = try await finder.content(of: file.blob, in: blobs) {
        try output.add(data, as: files.add(file, holding: data), modified: stamp)
      } else {
        files.addMissing(file)
      }
      progress(ExportProgress(.attachments, index + 1, of: wanted.count))
    }
    return files
  }

  // Markdown.

  private func addMarkdown(
    _ files: ExportFiles, to output: inout ExportOutput, isSingle: Bool, _ report: inout ExportReport, _ progress: ExportProgressHandler
  ) throws -> Set<ExportWarning.Code> {
    let paths = ExportPaths(content, .markdown, words)
    let export = MarkdownExport(content, paths, files, words, context, hasProperties: options.includesProperties)
    let hasRecords = options.includesProperties && !isSingle
    for folder in paths.folders { try output.add(Data(), as: folder + "/", modified: stamp) }
    var digests = [PageID: String]()
    /// The files that do not say all of their pages.
    var inexact = [PageID: String]()
    for (index, id) in content.order.enumerated() {
      try Task.checkCancellation()
      guard let page = content.pages[id] else { continue }
      if let path = paths[id]?.file {
        let shown = content.shown(on: id)
        let text = export.text(of: id, shown)
        let data = Data(text.utf8)
        try output.add(data, as: path, modified: stamp(page))
        ExportScan(shown, in: content, export.reach).report(on: id, to: &report)
        if hasRecords {
          digests[id] = sha256Hex(data)
          if !export.isExact(id, text) { inexact[id] = text }
        }
      }
      if let path = paths[id]?.table { try output.add(export.csv(of: id), as: path, modified: stamp(page)) }
      if options.includesProperties { reportDetails(of: page, .markdown, &report) }
      reportTable(of: page, .markdown, hasRecords: hasRecords, &report)
      progress(ExportProgress(.writing, index + 1, of: content.order.count))
    }
    for page in paths.misplaced { report.add(.deepFolders, on: page) }
    guard hasRecords else { return [] }
    // A reusable block is in no export, so what shows one is not promised to be kept.
    let inBlocks: Set<ExportWarning.Code> = [
      .colors, .dates, .pictureSizes, .tableLooks, .captions, .databaseViews, .shortenedTables, .conditionalBlocks, .blockLinks, .newerContent, .icons,
    ]
    var kept = inBlocks.union([.cellStyles, .pageDetails, .valueErrors, .deepFolders])
    var records = export.records(digests, inexact: inexact).encoded()
    if records.count > ExportSidecar.maximumBytes, !inexact.isEmpty {
      kept.subtract(inBlocks)
      // Without a digest a file is not taken for all of its page.
      records = export.records(digests.filter { inexact[$0.key] == nil }, inexact: [:]).encoded()
    }
    guard records.count <= ExportSidecar.maximumBytes else {
      report.add(.recordsLeftOut)
      return []
    }
    try output.add(records, as: ExportSidecar.fileName, modified: stamp)
    return kept
  }

  // A website.

  private func addSite(
    _ files: ExportFiles, to output: inout ExportOutput, isSingle: Bool, _ report: inout ExportReport, _ progress: ExportProgressHandler
  ) throws -> Set<ExportWarning.Code> {
    let export = HTMLExport(
      content: content, paths: ExportPaths(content, .html, words), files: files, words: words, context: context, hasProperties: options.includesProperties, isSingle: isSingle,
      title: title)
    if !isSingle {
      try output.add(Data(export.index().utf8), as: ExportPaths.index, modified: stamp)
      try output.add(Data(HTMLExport.stylesheet.utf8), as: ExportPaths.stylesheet, modified: stamp)
    }
    for (index, id) in content.order.enumerated() {
      try Task.checkCancellation()
      guard let page = content.pages[id] else { continue }
      if let path = export.paths[id]?.file {
        let shown = content.shown(on: id)
        try output.add(Data(export.text(of: id, shown).utf8), as: path, modified: stamp(page))
        ExportScan(shown, in: content, export.reach).report(on: id, to: &report)
      }
      if options.includesProperties { reportDetails(of: page, .html, &report) }
      reportTable(of: page, .html, hasRecords: false, &report)
      progress(ExportProgress(.writing, index + 1, of: content.order.count))
    }
    return []
  }

  // Tables.

  private func addTables(to output: inout ExportOutput, _ report: inout ExportReport, _ progress: ExportProgressHandler) throws -> Set<ExportWarning.Code> {
    let paths = ExportPaths(content, .csv, words)
    var writing = CSVWriter.Options()
    writing.protectsFormulas = options.protectsFormulas
    for (index, id) in content.order.enumerated() {
      try Task.checkCancellation()
      guard let page = content.pages[id] else { continue }
      if let path = paths[id]?.table, let table = content.tables[id] {
        try output.add(CSVWriter.data(rows(of: table), options: writing), as: path, modified: stamp(page))
      }
      let isTable = page.variant == .database || content.table(of: id) != nil
      if !page.blocks.isEmpty || !isTable { report.add(.textLeftOut, on: id) }
      reportTable(of: page, .csv, hasRecords: false, &report)
      progress(ExportProgress(.writing, index + 1, of: content.order.count))
    }
    return []
  }

  private func rows(of table: ExportTable) -> [[String]] {
    let isData = options.values == .data
    let text = ValueText(
      table.lookup, form: options.values, locale: context.locale, yes: isData ? "Yes" : words.yes, no: isData ? "No" : words.no, untitled: isData ? "" : words.untitled)
    let names = [words.name] + table.properties.map(\.name) + [words.tags, words.created, words.edited]
    return [names]
      + table.rows.map { row in [content.pages[row]?.record.title ?? ""] + table.fields.map { text.string(for: table.value($0.key, of: row), in: $0) } }
  }

  // What is left out.

  private func reportDetails(of page: ExportPage, _ medium: ExportReach.Medium, _ report: inout ExportReport) {
    let record = page.record
    switch record.icon {
    case .symbol: report.add(.icons, on: record.id)
    case .image: if medium == .markdown { report.add(.icons, on: record.id) }
    case .emoji: break
    case nil: if record.hasUnknownIcon { report.add(.icons, on: record.id) }
    }
    var hasMore = record.layout.font != .sans || record.layout.isFullWidth || record.layout.usesSmallText || record.hasUnknownCover
    switch record.cover {
    case .color: hasMore = true
    case .image: if medium == .markdown { hasMore = true }
    case nil: break
    }
    // A folder and a database without a text have no file to say these at the top of.
    if medium == .markdown, page.variant == .folder || (page.variant == .database && page.blocks.isEmpty), record.hasEmoji || !record.summary.isEmpty || !page.tags.isEmpty {
      hasMore = true
    }
    if hasMore { report.add(.pageDetails, on: record.id) }
  }

  private func reportTable(of page: ExportPage, _ medium: ExportReach.Medium, hasRecords: Bool, _ report: inout ExportReport) {
    let id = page.record.id
    if page.record.variant.known == nil { report.add(.newerContent, on: id) }
    if let table = content.tables[id] {
      report.add(table, medium, in: content, on: id)
      if !hasRecords, table.database.hasSavedViews { report.add(.savedViews, on: id) }
    } else if options.includesProperties, medium != .csv, case .database(let database) = page.record.place.container, let table = content.distantTables[database] {
      if medium == .markdown { report.add(.rowsAlone, on: id) }
      report.add(table, medium, in: content, of: id, on: id)
    }
  }
}

extension ExportReport {
  /// The cells of a table, or of one row of it, that a format cannot write as they are.
  mutating func add(_ table: ExportTable, _ medium: ExportReach.Medium, in content: ExportContent, of row: PageID? = nil, on page: PageID) {
    add(.newerContent, table.database.properties.count { $0.type.known == nil }, on: page)
    for row in row.map({ [$0] }) ?? table.rows {
      for field in table.properties {
        guard case .error(let code) = table.value(field.key, of: row) else { continue }
        if field.form.type != nil { add(ComputedValue.error(code) == .unsupported ? .newerContent : .valueErrors, on: page) }
      }
      for value in (table.cells[row] ?? [:]).values {
        switch value {
        case .text(let text): if medium == .markdown || medium == .csv, text.spans.contains(where: { $0.style != .plain }) { add(.cellStyles, on: page) }
        case .relation(let pages): if medium != .csv { add(.linksOutside, pages.count { content.pages[$0] == nil && table.lookup.page($0) != nil }, on: page) }
        default: break
        }
      }
    }
  }
}

extension DatabaseContent {
  /// Whether its views are more than the one plain table every database starts with.
  var hasSavedViews: Bool {
    views.count > 1
      || views.contains { view in view.layout != .table || view.filter != nil || !view.sorts.isEmpty || view.grouping != nil || !view.options.calculations.isEmpty }
  }
}
