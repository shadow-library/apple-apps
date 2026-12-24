import Foundation
import ShadowCore

/// Reads one file as a page, whatever its format.
struct PageFileReader: Sendable {
  let isNotion: Bool
  let isVault: Bool
  /// The app's own exports are read as they were written.
  let isOwn: Bool
  let zone: TimeZone
  let limits: MarkupLimits
  let makeID: @Sendable () -> UUID

  private static let latex = "latex"
  /// Elements that show something and have no block.
  private static let unsupported: Set<String> = ["canvas", "svg", "select", "applet"]

  /// `columns` are those of the database the page is a row of.
  func read(_ data: Data, _ file: ImportFile, columns: [String]?, _ follower: LinkFollower, _ notes: inout ImportNotes) throws(FolioError) -> ImportedPage {
    let text = try MarkupText.decode(data)
    if file.kind != .text { for picture in Self.oversizedPictures(in: text) { notes.add(.attachmentTooLarge, file.path, picture) } }
    var page: ImportedPage
    if file.kind == .html || (file.kind == .markdown && FileKind.looksLikeHTML(data)) {
      page = try html(text, follower, path: file.path, &notes)
    } else if file.kind == .markdown {
      page = try isNotion ? notion(text, columns: columns, follower) : markdown(text, columns: columns, follower)
      let equations = text.contains("$$") ? page.branches.reduce(0) { $0 + Self.count(.code, in: $1) { $0.attributes.language == Self.latex } } : 0
      if equations > 0 { notes.add(.equationAsCode, file.path, count: equations) }
    } else {
      var options = PlainTextReader.Options()
      options.limits = limits
      options.makeID = makeID
      page = ImportedPage()
      page.branches = try PlainTextReader.read(text, options: options)
    }
    page.mentions = follower.mentions
    return page
  }

  /// The beginnings of pictures that are written into the text and too large for its reader, which leaves them out.
  static func oversizedPictures(in text: String) -> [String] {
    guard text.utf8.count > MarkupLimits.embeddedPicture else { return [] }
    let ends = Set(" \n\r\t\"'()<>".utf8)
    return text.components(separatedBy: "data:image/").dropFirst().compactMap { part in
      let length = part.utf8.firstIndex(where: ends.contains).map { part.utf8.distance(from: part.startIndex, to: $0) } ?? part.utf8.count
      return length + 11 > MarkupLimits.embeddedPicture ? "data:image/" + part.prefix(29) : nil
    }
  }

  // Markdown.

  private func options(_ follower: LinkFollower) -> MarkdownReader.Options {
    var options = MarkdownReader.Options()
    options.resolver = follower.resolver
    options.limits = limits
    options.makeID = makeID
    return options
  }

  private func notion(_ text: String, columns: [String]?, _ follower: LinkFollower) throws(FolioError) -> ImportedPage {
    let (text, values) = NotionPage.split(text, columns: columns ?? [])
    var options = options(follower)
    options.takesTitle = true
    options.readsFrontMatter = false
    options.keepsLineBreaks = true
    options.readsIndentedCode = false
    let document = try MarkdownReader.read(text, options: options)
    var page = ImportedPage()
    page.title = document.title
    page.branches = document.branches
    page.values = values.map { (HTMLTable.Column(name: $0.column), ImportCell($0.text)) }
    return page
  }

  private func markdown(_ text: String, columns: [String]?, _ follower: LinkFollower) throws(FolioError) -> ImportedPage {
    var options = options(follower)
    options.takesTitle = isOwn
    options.keepsLineBreaks = !isOwn && (isVault || !Self.isWrapped(text))
    let document = try MarkdownReader.read(text, options: options)
    let places = Dictionary(FrontMatterNames.names(of: columns ?? []).enumerated().map { ($1.lowercased(), $0) }) { first, _ in first }
    var page = ImportedPage()
    var rest = [MarkupField]()
    for field in document.frontMatter {
      guard let place = places[field.name.lowercased()], let columns else {
        rest.append(field)
        continue
      }
      page.values.append((HTMLTable.Column(name: columns[place]), ImportCell(field.text, entries: field.isList ? field.values : nil)))
      page.fields[place] = field.text
    }
    let head = PageHead(rest, zone: zone, file: follower.resolver.file)
    page.hasHead = rest.contains { ["title", "created", "edited"].contains($0.name) }
    page.branches = document.branches
    page.title = head.title ?? document.title
    if !isOwn { takeTitle(of: &page) }
    page.icon = head.icon
    page.cover = head.cover
    page.summary = head.summary
    page.tags = head.tags
    page.createdAt = head.createdAt
    page.editedAt = head.editedAt
    if !head.others.isEmpty { page.table = table(of: head.others) }
    return page
  }

  /// A first heading is the page's title when it is the only one of its level, or when the front matter gives the same title.
  private func takeTitle(of page: inout ImportedPage) {
    guard let first = page.branches.first, first.block.type == .heading1, first.children.isEmpty, !first.block.text.isBlank else { return }
    let words = first.block.text.plain
    if let title = page.title {
      if OptionList.key(title) == OptionList.key(words) { page.branches.removeFirst() }
    } else if !page.branches.dropFirst().contains(where: { $0.block.type == .heading1 }) {
      page.title = words
      page.branches.removeFirst()
    }
  }

  private func table(of fields: [MarkupField]) -> BlockBranch {
    Self.table(of: fields.map { ($0.name, RichText($0.values.joined(separator: $0.values.contains { $0.contains(",") } ? "\n" : ", "))) }, makeID)
  }

  static func table(of values: [(name: String, text: RichText)], _ makeID: @escaping @Sendable () -> UUID) -> BlockBranch {
    BlockMaker(resolver: MarkupResolver(), makeID: makeID).table(values.map { [(0, RichText($0.name)), (1, $0.text)] }, width: 2, hasHeaderRow: false, hasHeaderColumn: true)
  }

  /// Whether the lines of the text end where an editor's margin was, so that a line break means a space.
  static func isWrapped(_ text: String) -> Bool {
    var lengths = [Int]()
    var last: Substring?
    for line in text.withPlainBreaks.split(separator: "\n", omittingEmptySubsequences: false).prefix(4000) {
      let isPlain = line.first.map { $0.isLetter || $0.isNumber || "\"'(*_[`".contains($0) } ?? false
      if isPlain, let last { lengths.append(last.count) }
      last = isPlain ? line : nil
    }
    return lengths.count >= 2 && lengths.count { (55...130).contains($0) } * 10 >= lengths.count * 7
  }

  // HTML.

  private func html(_ text: String, _ follower: LinkFollower, path: String, _ notes: inout ImportNotes) throws(FolioError) -> ImportedPage {
    let isExport = text.contains("page-title")
    var options = HTMLReader.Options()
    options.takesTitle = !isExport
    options.resolver = follower.resolver
    options.limits = limits
    options.makeID = makeID
    let document = try HTMLReader.read(text, options: options)
    let equations = text.components(separatedBy: "application/x-tex").count - 1
    if equations > 0 { notes.add(.equationAsCode, path, count: equations) }
    if !isExport { for (name, count) in Self.unsupported(in: text) { notes.add(.unsupportedBlock, path, name, count: count) } }
    var page = ImportedPage()
    page.title = document.title
    page.icon = document.icon
    page.cover = document.cover.map { .image($0, offset: Self.offset(of: text)) }
    page.summary = document.summary ?? (isExport ? "" : document.meta["description"]?.text ?? "")
    page.branches = document.branches
    page.anchors = document.anchors
    page.isIndex = document.meta[HTMLExport.indexMark] != nil
    let tags = isExport ? document.meta.filter { $0.name == HTMLExport.tagMark }.map(\.text) : []
    if !tags.isEmpty { page.tags = tags }
    if isExport {
      page.createdAt = document.meta["created"].flatMap { PageHead.instant($0.text, zone) }
      page.editedAt = document.meta["edited"].flatMap { PageHead.instant($0.text, zone) }
    }
    for table in document.tables {
      guard table.role == .properties else {
        page.tables.append(table)
        continue
      }
      for (column, cell) in zip(table.columns, table.rows.first ?? []) where tags.isEmpty || cell.options.map(\.name) != tags { page.values.append((column, ImportCell(cell))) }
    }
    return page
  }

  /// Where the export says the visible band of the cover is, in thousandths from the top.
  private static func offset(of text: String) -> Int {
    guard let image = text.range(of: "\"page-cover-image\""),
      let position = text[image.upperBound...].prefix(4000).prefix(while: { $0 != ">" }).firstRange(of: "object-position:center ")
    else {
      return 500
    }
    let percent = text[position.upperBound...].prefix { $0.isNumber || $0 == "." }
    return Double(percent).map { Int(min(max($0 * 10, 0), 1000).rounded()) } ?? 500
  }

  private static func unsupported(in text: String) -> [(name: String, count: Int)] {
    var tokens = HTMLTokens(Array(text.utf8))
    var counts = [String: Int]()
    while let token = tokens.next() {
      guard case .tag(let tag) = token, !tag.isEnd else { continue }
      if tag.tag.holdsRawText, !tag.isSelfClosing { _ = tokens.rawText(of: tag.name) }
      let isField = tag.name == "input" && !["checkbox", "hidden", "submit", "button", "reset"].contains(tag["type"]?.lowercased() ?? "text")
      if isField || (unsupported.contains(tag.name) && tag["aria-hidden"] != "true") { counts[tag.name, default: 0] += 1 }
    }
    return counts.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
  }

  private static func count(_ type: BlockType, in branch: BlockBranch, where matches: (Block) -> Bool) -> Int {
    branch.children.reduce(branch.block.type == type && matches(branch.block) ? 1 : 0) { $0 + count(type, in: $1, where: matches) }
  }
}
