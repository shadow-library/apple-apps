import Foundation

/// Builds blocks from HTML in one pass. Open elements and the blocks being filled are two stacks, so that a style left open or closed in the wrong order never tears
/// the blocks apart, and no input makes the call stack grow.
struct HTMLBuilder {
  /// What a line of text becomes when it ends.
  struct Line {
    var type = BlockType.paragraph
    var color: FolioColor?
    var isChecked = false
    var isPageLink = false
  }

  struct Element {
    let tag: HTMLTag
    let isInline: Bool
    var effect: HTMLEffect?
    var line: Line?
    /// The item a list makes, set for `ul` and `ol`.
    var item: BlockType?
    var isToggleList = false
    var isPageIcon = false
    var isHidden = false
    /// Set once a film or sound has given its address.
    var hasMedia = false
    /// The frame the element opened; it closes with the element.
    var frame: Int?
    var link: OpenLink?
    /// Where a `time` element's words start, and the date its attributes give.
    var date: OpenDate?
    var style = InlineStyle.plain
    var keepsSpace = false
  }

  struct OpenLink {
    let address: String
    let frame: Int
    var start: Int
  }

  struct OpenDate {
    var value: DateValue?
    let frame: Int
    var start: Int
  }

  enum Slot {
    case title
    case summary
    case icon(isOfPage: Bool)
    case toggleTitle
    case caption
    case collectionTitle
    case option(FolioColor?)
    case bookmarkTitle
    case bookmarkSummary
  }

  struct Frame {
    enum Kind {
      case root
      /// A block with its own text, taken from the first line in it, and other blocks nested in it.
      case holder(Block)
      case nested
      case columns
      case column(share: Int?)
      case code(language: String?)
      case figure
      /// The last of the open tables.
      case table
      case cell(HTMLCellDraft)
      case bookmark(Block)
      case capture(Slot)
    }

    var kind: Kind
    let depth: Int
    var takesText = false
    /// Whether an emoji at the start of a callout's text is its icon.
    var takesIcon = true
    var content = InlineContent()
    /// A space that counts only when more text follows on the line.
    var pendingSpace: InlineStyle?
    var isLineStart = true
    var children = [BlockBranch]()
    var code = ""
    var captions = [RichText]()
    var options = [HTMLCell.Option]()
    /// The names of a block that is only made when the frame closes.
    var anchors = [String]()
  }

  static let deepestElement = 256
  private static let mostAnchors = 64

  let maker: BlockMaker
  private let blockLimit: Int
  private var tokens: HTMLTokens
  private(set) var blockCount = 0
  private var document = HTMLDocument()
  var elements = [Element]()
  private var ignored = [HTMLTag: Int]()
  var frames = [Frame(kind: .root, depth: 0)]
  /// The open tables stand beside their frames, since taking one out of its frame and putting it back would copy all its rows for every cell.
  private var tables = [HTMLTableDraft]()
  private var hiddenCount = 0
  private var hasPageTitle = false
  private var collectionTitle: RichText?
  private var formula: String?
  /// Names that belong to the next block.
  private var openAnchors = [String]()

  init(_ bytes: [UInt8], _ maker: BlockMaker, blockLimit: Int) {
    tokens = HTMLTokens(bytes)
    self.maker = maker
    self.blockLimit = blockLimit
  }

  mutating func read() -> HTMLDocument {
    let bytes = tokens.bytes
    while blockCount <= blockLimit, let token = tokens.next() {
      switch token {
      case .text(let range): if hiddenCount == 0 || formula != nil { add(CharacterReference.decoded(bytes, range, lenient: true)) }
      case .plain(let range): if hiddenCount == 0 { add(bytes.text(range)) }
      case .comment: break
      case .tag(let tag): if tag.isEnd { end(tag) } else { start(tag) }
      }
    }
    while frames.count > 1 { closeFrame() }
    flush()
    emitUnusedTitle()
    document.branches = frames[0].children
    return document
  }

  var top: Int { frames.count - 1 }
  private var style: InlineStyle { elements.last?.style ?? .plain }

  // Text.

  private mutating func add(_ words: String) {
    let text = words.utf8.contains(0xEF) ? words.replacingOccurrences(of: "\u{FEFF}", with: "") : words
    if formula != nil {
      formula?.append(text)
      return
    }
    if case .code = frames[top].kind {
      frames[top].code += text
      return
    }
    guard elements.last?.keepsSpace ?? false else {
      addCollapsed(text)
      return
    }
    // The space between the elements of a page that is laid out in its source is no text.
    if frames[top].content.isEmpty, !(elements.last?.isInline ?? false), text.allSatisfy(\.isWhitespace) { return }
    addPendingSpace()
    frames[top].content.append(text.withPlainBreaks, style)
    frames[top].isLineStart = text.hasSuffix("\n")
  }

  private mutating func addPendingSpace() {
    if let space = frames[top].pendingSpace { frames[top].content.append(" ", space) }
    frames[top].pendingSpace = nil
  }

  private mutating func addCollapsed(_ text: String) {
    let style = style
    var words = [UInt8]()
    var hasSpace = false
    func take(_ frame: inout Frame) {
      guard !words.isEmpty else { return }
      if let space = frame.pendingSpace { frame.content.append(" ", space) }
      frame.pendingSpace = nil
      frame.content.append(String(decoding: words, as: UTF8.self), style)
      frame.isLineStart = false
      words = []
    }
    for byte in text.utf8 {
      if MarkupByte.isWhitespace(byte) {
        hasSpace = true
        continue
      }
      if hasSpace {
        if words.isEmpty {
          if !frames[top].isLineStart, frames[top].pendingSpace == nil { frames[top].pendingSpace = style }
        } else {
          words.append(MarkupByte.space)
        }
        hasSpace = false
      }
      words.append(byte)
    }
    take(&frames[top])
    if hasSpace, !frames[top].isLineStart, frames[top].pendingSpace == nil { frames[top].pendingSpace = style }
  }

  private mutating func addBreak() {
    if case .code = frames[top].kind {
      frames[top].code += "\n"
      return
    }
    frames[top].pendingSpace = nil
    frames[top].content.appendBreak("\n", style)
    frames[top].isLineStart = true
  }

  // Lines.

  /// Ends the running line of text and makes its blocks.
  private mutating func flush() {
    if case .code = frames[top].kind {
      if !frames[top].code.isEmpty, !frames[top].code.hasSuffix("\n") { frames[top].code += "\n" }
      return
    }
    frames[top].pendingSpace = nil
    frames[top].isLineStart = true
    guard !frames[top].content.isEmpty else { return }
    var content = InlineContent()
    swap(&content, &frames[top].content)
    for index in elements.indices where elements[index].isInline {
      if elements[index].link?.frame == top { elements[index].link?.start = 0 }
      if elements[index].date?.frame == top { elements[index].date?.start = 0 }
    }
    content.dropTrailingBreak()
    let line = currentLine
    if frames[top].takesText, frames[top].children.isEmpty {
      frames[top].takesText = false
      if line.type == .paragraph, !line.isPageLink, case .holder(var block) = frames[top].kind {
        let (text, blocks) = content.split()
        block.text = text
        if block.attributes.color == nil { block.attributes.color = line.color }
        frames[top].kind = .holder(block)
        for block in blocks { emit(BlockBranch(block)) }
        return
      }
    }
    for part in content.parts {
      switch part {
      case .block(let block): emit(BlockBranch(block))
      case .text(let words):
        if line.isPageLink, words.spans.count == 1, case .page(let page) = words.spans[0].style.target {
          emit(BlockBranch(maker.block(.pageLink) { $0.attributes.page = page }))
        } else {
          emit(
            BlockBranch(
              maker.block(line.type, words) { block in
                block.attributes.color = line.color
                block.isChecked = line.isChecked
              }))
        }
      }
    }
  }

  private var currentLine: Line {
    for element in elements.reversed() {
      if let line = element.line { return line }
      if element.frame != nil { break }
    }
    return Line()
  }

  mutating func emit(_ branch: BlockBranch) {
    emitUnusedTitle()
    takeAnchors(branch.block.id)
    blockCount += 1
    frames[top].children.append(branch)
  }

  private mutating func noteAnchor(of tag: HTMLTagToken) {
    guard let name = tag["id"] ?? (tag.tag == .a ? tag["name"] : nil), !name.isEmpty, openAnchors.count < Self.mostAnchors else { return }
    if tag.tag.endsParagraph { flush() }
    openAnchors.append(name)
  }

  private mutating func takeAnchors(_ block: BlockID) {
    guard !openAnchors.isEmpty else { return }
    for name in openAnchors where document.anchors[name] == nil { document.anchors[name] = block }
    openAnchors = []
  }

  /// The name of a database whose table did not follow stays in the page.
  private mutating func emitUnusedTitle() {
    guard let title = collectionTitle else { return }
    collectionTitle = nil
    if !title.isBlank { emit(BlockBranch(maker.block(.heading3, title))) }
  }

  // Elements.

  private mutating func push(_ element: Element) {
    var element = element
    element.style = style
    element.keepsSpace = elements.last?.keepsSpace ?? false
    Self.apply(&element)
    if element.isHidden { hiddenCount += 1 }
    elements.append(element)
  }

  private static func apply(_ element: inout Element) {
    element.effect?.apply(to: &element.style)
    if let keepsSpace = element.effect?.keepsSpace { element.keepsSpace = keepsSpace }
  }

  /// Takes elements out and works out the styles of those that stay above them.
  private mutating func removeElements(from index: Int, keeping stays: (Element) -> Bool) {
    let above = elements[(index + 1)...].filter(stays)
    hiddenCount -= elements[index...].count(where: \.isHidden) - above.count(where: \.isHidden)
    elements.removeSubrange(index...)
    for var element in above {
      element.style = style
      element.keepsSpace = elements.last?.keepsSpace ?? false
      if case .target(let target)? = element.link.flatMap({ maker.meaning(of: $0.address) }) { element.style.target = target }
      Self.apply(&element)
      elements.append(element)
    }
  }

  private mutating func openFrame(_ kind: Frame.Kind, takesText: Bool = false, isNested: Bool = false) -> Int {
    frames.append(Frame(kind: kind, depth: frames[top].depth + (isNested ? 1 : 0), takesText: takesText))
    switch kind {
    case .holder(let block): takeAnchors(block.id)
    case .table, .figure, .code, .bookmark: swap(&frames[top].anchors, &openAnchors)
    default: break
    }
    return top
  }

  private var canNest: Bool { frames[top].depth < MarkupLimits.depth }

  private mutating func start(_ tag: HTMLTagToken) {
    if tag.tag.holdsRawText {
      startRawText(tag)
      return
    }
    if hiddenCount > 0 {
      startHidden(tag)
      return
    }
    guard tag.tag != .other else { return }
    endImplied(by: tag.tag)
    guard elements.count < Self.deepestElement || tag.tag.isVoid else {
      if !tag.tag.isInline { flush() }
      if !tag.isSelfClosing { ignored[tag.tag, default: 0] += 1 }
      return
    }
    let effect = HTMLEffect(of: tag)
    if effect.isHidden || tag["aria-hidden"] == "true" || tag.tag.isHidden || tag.has("markdown-alert-title") || tag.has("bookmark-href") {
      guard !tag.tag.isVoid else { return }
      noteColumnType(tag)
      let address = tag.tag == .video || tag.tag == .audio ? tag.address("src") : tag.tag == .object ? tag.address("data") : nil
      if let address { addMedia(address, tag["title"]) }
      push(Element(tag: tag.tag, isInline: false, isHidden: true, hasMedia: address != nil))
      return
    }
    noteAnchor(of: tag)
    if startMarked(tag, effect) { return }
    if tag.tag.isInline { startInline(tag, effect) } else { startBlock(tag, effect) }
  }

  /// Within what is not shown, only the source of a formula and the address of a film count.
  private mutating func startHidden(_ tag: HTMLTagToken) {
    if tag.name == "annotation", tag["encoding"] == "application/x-tex" { formula = "" }
    if tag.tag == .source, let parent = elements.last, parent.tag == .video || parent.tag == .audio, !parent.hasMedia, let address = tag.address("src") {
      addMedia(address, nil)
      elements[elements.count - 1].hasMedia = true
    }
    guard !tag.tag.isVoid, !tag.isSelfClosing, tag.tag != .other else { return }
    if elements.count < Self.deepestElement { push(Element(tag: tag.tag, isInline: false, isHidden: true)) } else { ignored[tag.tag, default: 0] += 1 }
  }

  private mutating func startRawText(_ tag: HTMLTagToken) {
    guard !tag.isSelfClosing || tag.tag == .script || tag.tag == .style || tag.tag == .title else { return }
    let range = tokens.rawText(of: tag.name)
    guard hiddenCount == 0 else { return }
    switch tag.tag {
    case .title:
      let words = CharacterReference.decoded(tokens.bytes, range, lenient: true).split(whereSeparator: \.isWhitespace).joined(separator: " ")
      if document.title == nil, !words.isEmpty { document.title = words }
    case .iframe:
      flush()
      if let address = tag.address("src"), MarkupAddress.isWeb(address.hasPrefix("//") ? "https:" + address : address) { emitBookmark(address, title: tag["title"]) }
    case .textarea: add(CharacterReference.decoded(tokens.bytes, range, lenient: true))
    default: break
    }
  }

  private mutating func emitBookmark(_ address: String, title: String?) {
    emit(
      BlockBranch(
        maker.block(.bookmark) { block in
          block.attributes.url = address.hasPrefix("//") ? "https:" + address : address
          block.attributes.linkTitle = title.flatMap { $0.isEmpty ? nil : $0 }
        }))
  }

  private mutating func addMedia(_ address: String, _ title: String?) {
    let words = title.flatMap { $0.isEmpty ? nil : $0 } ?? ""
    switch maker.meaning(of: address) {
    case .file(let file): frames[top].content.append(maker.file(file, address, label: RichText(words)))
    case .target(let target): frames[top].content.append(words.isEmpty ? address : words, InlineStyle(target: target))
    case nil: break
    }
  }

  /// In a Notion export the picture beside a column's name says what the column holds.
  private mutating func noteColumnType(_ tag: HTMLTagToken) {
    guard tag.tag == .svg, let name = tag.classes.first(where: { $0.hasPrefix("types") }),
      let index = frames.lastIndex(where: { if case .cell = $0.kind { true } else { false } }), case .cell(var cell) = frames[index].kind
    else { return }
    cell.typeName = String(name.dropFirst(5))
    frames[index].kind = .cell(cell)
  }

  // Ends.

  private mutating func end(_ tag: HTMLTagToken) {
    if tag.name == "annotation", let source = formula {
      endFormula(source)
      return
    }
    if tag.tag == .br {
      if hiddenCount == 0 { addBreak() }
      return
    }
    if let count = ignored[tag.tag], count > 0 {
      ignored[tag.tag] = count - 1
      if hiddenCount == 0, !tag.tag.isInline { flush() }
      return
    }
    guard tag.tag != .other, let index = open(tag.tag) else { return }
    endElement(at: index)
  }

  /// The nearest open element an end tag may close: not one outside the cell or figure the tag stands in.
  private func open(_ tag: HTMLTag) -> Int? {
    for index in elements.indices.reversed() {
      let found = elements[index].tag
      if found == tag || (tag.headingLevel != nil && found.headingLevel != nil) { return index }
      switch tag {
      case .table, .html, .body, .article, .main: continue
      case .td, .th, .tr, .thead, .tbody, .tfoot, .caption: if found == .table { return nil }
      default: if found.isScope { return nil }
      }
    }
    return nil
  }

  private mutating func endElement(at index: Int) {
    let element = elements[index]
    if element.isInline {
      if element.tag == .q { add("”") }
      if let link = element.link { endLink(link) }
      if let date = element.date { endDate(date) }
      removeElements(from: index) { _ in true }
      return
    }
    if !element.isHidden {
      if let frame = element.frame { while frames.count > frame { closeFrame() } } else { flushInnermost(above: index) }
    }
    let endsStyles = element.tag.isScope || element.frame != nil && element.tag.isInline
    removeElements(from: index) { !endsStyles && $0.isInline && $0.tag.isFormatting }
    if element.tag == .tr, case .table = frames[top].kind { tables[tables.count - 1].endRow() }
    if hiddenCount == 0, let source = formula { endFormula(source) }
  }

  private mutating func flushInnermost(above index: Int) {
    if let frame = elements[index...].compactMap(\.frame).first { while frames.count > frame { closeFrame() } }
    flush()
  }

  private mutating func endLink(_ link: OpenLink) {
    guard link.frame == top else { return }
    let inner = frames[top].content.cut(from: link.start)
    var outer = style
    outer.target = nil
    if inner.isEmpty, case .target(.url)? = maker.meaning(of: link.address) { return }
    frames[top].content.append(inner, linkedTo: link.address, maker, outer)
    frames[top].isLineStart = false
  }

  private mutating func endDate(_ date: OpenDate) {
    guard date.frame == top else { return }
    let inner = frames[top].content.cut(from: date.start)
    let words = inner.split().text
    let label = words.plain.hasPrefix("@") ? String(words.plain.dropFirst()) : words.plain
    guard let value = date.value ?? WrittenDate.value(of: label) else {
      frames[top].content.append(inner)
      return
    }
    frames[top].content.appendMention(label.isEmpty ? value.text : label, of: .date(value), words, style)
    frames[top].isLineStart = false
  }

  private mutating func endFormula(_ source: String) {
    formula = nil
    let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    if case .figure = frames[top].kind {
      emit(BlockBranch(maker.block(.code, RichText(text)) { $0.attributes.language = "latex" }))
    } else {
      addPendingSpace()
      frames[top].content.append(text, InlineStyle(marks: .code))
      frames[top].isLineStart = false
    }
  }

  /// Ends what a start tag ends without saying so, as a second `<li>` ends the first.
  private mutating func endImplied(by tag: HTMLTag) {
    if tag.endsParagraph, let index = innermost(where: { $0 == .p }, within: { $0.isScope || $0 == .li }) { endElement(at: index) }
    switch tag {
    case .li: if let index = innermost(where: { $0 == .li }, within: { $0.isScope || $0 == .ul || $0 == .ol || $0 == .menu || $0 == .dir }) { endElement(at: index) }
    case .dt, .dd: if let index = innermost(where: { $0 == .dt || $0 == .dd }, within: { $0.isScope || $0 == .dl }) { endElement(at: index) }
    case .h1, .h2, .h3, .h4, .h5, .h6: if let index = elements.lastIndex(where: { !$0.isInline }), elements[index].tag.headingLevel != nil { endElement(at: index) }
    case .a: if let index = innermost(where: { $0 == .a }, within: \.isScope) { endElement(at: index) }
    case .td, .th: endCells(before: [.td, .th])
    case .tr: endCells(before: [.td, .th, .tr])
    case .thead, .tbody, .tfoot: endCells(before: [.td, .th, .tr, .thead, .tbody, .tfoot, .caption])
    default: break
    }
  }

  private mutating func endCells(before tags: Set<HTMLTag>) {
    guard let table = elements.lastIndex(where: { $0.tag == .table }), let index = elements[table...].firstIndex(where: { tags.contains($0.tag) }) else { return }
    endElement(at: index)
  }

  private func innermost(where matches: (HTMLTag) -> Bool, within isLimit: (HTMLTag) -> Bool) -> Int? {
    for index in elements.indices.reversed() {
      if matches(elements[index].tag) { return index }
      if isLimit(elements[index].tag) { return nil }
    }
    return nil
  }
}

// What each element starts.

extension HTMLBuilder {
  private mutating func startInline(_ tag: HTMLTagToken, _ effect: HTMLEffect) {
    switch tag.tag {
    case .br:
      // A browser puts one at the end of what it copies, which is no line.
      if !tag.has("Apple-interchange-newline") { addBreak() }
      return
    case .wbr: return
    case .img:
      addImage(tag)
      return
    case .q: add("“")
    case .code: if case .code(nil) = frames[top].kind { frames[top].kind = .code(language: Self.language(of: tag)) }
    default: break
    }
    var element = Element(tag: tag.tag, isInline: true, effect: effect.isEmpty ? nil : effect)
    if tag.tag == .a, let address = tag.address("href"), !address.isEmpty {
      element.link = OpenLink(address: address, frame: top, start: beginLink())
      push(element)
      if case .target(let target)? = maker.meaning(of: address) { elements[elements.count - 1].style.target = target }
      return
    }
    if tag.tag == .time {
      element.date = OpenDate(value: (tag["data-range"] ?? tag["datetime"]).flatMap { WrittenDate.value(of: $0) }, frame: top, start: beginLink())
    }
    if style.target != nil, tag["style"] != nil { element.effect?.color = nil }
    push(element)
  }

  /// A space before a link belongs in front of it.
  private mutating func beginLink() -> Int {
    addPendingSpace()
    return frames[top].content.begin()
  }

  private mutating func startBlock(_ tag: HTMLTagToken, _ effect: HTMLEffect) {
    var element = Element(tag: tag.tag, isInline: false, effect: effect.isEmpty ? nil : effect)
    let color = HTMLEffect.blockColor(of: tag)
    if let color, color.isBackground, element.effect?.highlight == nil {
      element.effect = element.effect ?? HTMLEffect()
      element.effect?.highlight = .some(color.color)
    }
    switch tag.tag {
    case .html:
      if document.language == nil { document.language = tag["lang"] }
      return
    case .meta:
      if let name = tag["name"] ?? tag["property"], let content = tag["content"] { document.meta.append(MarkupField(name, content)) }
      return
    case .body, .head, .link, .base, .picture, .source, .param, .track, .area, .map: return
    case .hr:
      flush()
      emit(BlockBranch(maker.block(.divider)))
      return
    case .input:
      addInput(tag)
      return
    case .embed:
      if let address = tag.address("src") { addMedia(address, tag["title"]) }
      return
    case .ul, .ol, .menu, .dir: startList(tag, &element)
    case .li: startItem(tag, &element)
    case .blockquote:
      flush()
      if canNest { element.frame = openFrame(.holder(maker.block(.quote) { $0.attributes.color = color?.color }), takesText: true, isNested: true) }
    case .aside: startCallout(tag, &element)
    case .details:
      flush()
      if canNest { element.frame = openFrame(.holder(maker.block(.toggle) { $0.attributes.color = color?.color }), isNested: true) }
    case .summary:
      flush()
      if case .holder = frames[top].kind {
        element.frame = openFrame(.capture(.toggleTitle))
        element.line = Self.toggleHeading(tag)
        if element.line != nil { element.effect = nil }
      }
    case .pre:
      flush()
      element.frame = openFrame(.code(language: Self.language(of: tag) ?? elements.reversed().prefix(3).compactMap { $0.effect?.language }.first))
      tokens.skipLineBreak()
    case .figure:
      flush()
      element.frame = openFrame(.figure)
    case .figcaption, .caption:
      flush()
      element.frame = openFrame(.capture(.caption))
    case .table:
      flush()
      let role: HTMLTable.Role? = tag.has("properties") ? .properties : tag.has("collection-content") ? .collection : nil
      element.frame = openFrame(.table)
      tables.append(HTMLTableDraft(tag, role: role, title: role == .collection ? collectionTitle : nil))
      if role == .collection { collectionTitle = nil }
    case .thead, .tbody, .tfoot, .tr, .td, .th, .col, .colgroup:
      startTablePart(tag, &element)
      if tag.tag.isVoid { return }
    case .h1, .h2, .h3, .h4, .h5, .h6:
      flush()
      let level = (1...3).first { tag.has("heading-\($0)") } ?? tag.tag.headingLevel
      element.line = Line(type: level == 1 ? .heading1 : level == 2 ? .heading2 : .heading3, color: color.flatMap { $0.isBackground ? nil : $0.color })
    case .dt:
      flush()
      element.effect = element.effect ?? HTMLEffect()
      element.effect?.adds.insert(.bold)
      element.line = Line()
    default:
      flush()
      if tag.tag == .p || color != nil { element.line = Line(color: color.flatMap { $0.isBackground ? nil : $0.color }, isPageLink: tag.has("page-link")) }
      if let language = Self.language(of: tag) {
        element.effect = element.effect ?? HTMLEffect()
        element.effect?.language = language
      }
    }
    if !tag.tag.isVoid { push(element) }
  }

  /// Elements whose class says more than their name: those of a Notion export, GitHub's notes, and our own.
  private mutating func startMarked(_ tag: HTMLTagToken, _ effect: HTMLEffect) -> Bool {
    let classes = tag.classes
    guard !classes.isEmpty else { return false }
    var element = Element(tag: tag.tag, isInline: false, effect: effect.isEmpty ? nil : effect)
    func has(_ name: String) -> Bool { classes.contains { $0 == name } }
    if tag.tag == .img {
      if has("page-cover-image") {
        document.cover = tag.address("src").flatMap(maker.file(at:))
        return true
      }
      guard has("icon") || has("notion-static-icon") else { return false }
      if let file = tag.address("src").flatMap(maker.file(at:)) { setIcon(.image(file.blob), isOfPage: isInPageIcon) }
      return true
    }
    if has("page-title"), !hasPageTitle {
      flush()
      hasPageTitle = true
      element.frame = openFrame(.capture(.title))
    } else if has("page-description") {
      flush()
      element.frame = openFrame(.capture(.summary))
    } else if has("page-header-icon") {
      flush()
      element.isPageIcon = true
    } else if has("icon"), tag.tag == .span || tag.tag == .div {
      if let symbol = tag["data-symbol"] {
        let words = symbol.split(separator: ",", maxSplits: 1).map(String.init)
        if let name = words.first { setIcon(.symbol(name, words.count > 1 ? FolioColor(rawValue: words[1]) : nil), isOfPage: isInPageIcon) }
      }
      element.frame = openFrame(.capture(.icon(isOfPage: isInPageIcon)))
    } else if has("collection-title") {
      flush()
      element.frame = openFrame(.capture(.collectionTitle))
    } else if has("callout") || has("markdown-alert") {
      startCallout(tag, &element)
    } else if has("indented") {
      flush()
      if canNest { element.frame = openFrame(.nested, isNested: true) }
    } else if has("column-list") || has("columns"), tag.tag == .div {
      flush()
      if canNest { element.frame = openFrame(.columns, isNested: true) }
    } else if has("column"), tag.tag == .div, case .columns = frames[top].kind {
      flush()
      element.frame = openFrame(.column(share: Self.share(of: tag)), isNested: true)
    } else if has("checkbox"), tag.tag == .div || tag.tag == .span {
      setChecked(has("checkbox-on"))
    } else if has("contents") || has("table_of_contents"), tag.tag == .nav {
      flush()
      emit(BlockBranch(maker.block(.contents)))
      element.isHidden = true
    } else if has("breadcrumb") || has("subpages"), tag.tag == .nav {
      // The ways between the pages of a site are no part of its text.
      flush()
      element.isHidden = true
    } else if has("selected-value") || has("status-value"), case .cell = frames[top].kind {
      element.frame = openFrame(.capture(.option(HTMLEffect.blockColor(of: tag)?.color)))
    } else if tag.tag == .a, has("bookmark"), let address = tag.address("href") {
      flush()
      element.frame = openFrame(.bookmark(maker.block(.bookmark) { $0.attributes.url = MarkupAddress.isAllowed(address) ? address : nil }))
    } else if has("bookmark-title") {
      element.frame = openFrame(.capture(.bookmarkTitle))
    } else if has("bookmark-description") {
      element.frame = openFrame(.capture(.bookmarkSummary))
    } else if has("link-to-page"), tag.tag == .figure {
      flush()
      element.line = Line(isPageLink: true)
    } else {
      return false
    }
    push(element)
    return true
  }

  private var isInPageIcon: Bool { elements.contains(where: \.isPageIcon) }

  private mutating func startCallout(_ tag: HTMLTagToken, _ element: inout Element) {
    flush()
    guard canNest else { return }
    var block = maker.block(.callout) { $0.attributes.color = HTMLEffect.blockColor(of: tag)?.color }
    if let kind = tag.classes.first(where: { $0.hasPrefix("markdown-alert-") }) { MarkdownCallout.named(String(kind.dropFirst(15))).apply(to: &block) }
    element.frame = openFrame(.holder(block), takesText: true, isNested: true)
    frames[top].takesIcon = !tag.has("no-icon")
    element.effect?.highlight = nil
  }

  private mutating func startList(_ tag: HTMLTagToken, _ element: inout Element) {
    flush()
    element.item = tag.tag == .ol ? .numbered : tag.has("to-do-list") ? .todo : .bulleted
    element.isToggleList = tag.has("toggle")
    // A list directly in a list belongs to the item before it, as Google Docs writes nested lists.
    let around = elements.reversed().first { $0.item != nil || $0.tag == .li || $0.tag.isScope }
    if around?.item != nil, !frames[top].children.isEmpty, canNest { element.frame = openFrame(.nested, isNested: true) }
  }

  private mutating func startItem(_ tag: HTMLTagToken, _ element: inout Element) {
    flush()
    let list = elements.last { $0.item != nil }
    guard canNest else { return }
    element.isToggleList = list?.isToggleList ?? false
    let color = HTMLEffect.blockColor(of: tag)
    let block = maker.block(list?.item ?? .bulleted) { $0.attributes.color = color.flatMap { $0.isBackground ? nil : $0.color } }
    element.frame = openFrame(.holder(block), takesText: true, isNested: true)
  }

  /// Notion writes a toggle heading as a toggle whose title has a heading's size.
  private static func toggleHeading(_ tag: HTMLTagToken) -> Line? {
    guard let style = tag["style"] else { return nil }
    let values = Dictionary(HTMLEffect.declarations(in: style).map { ($0.name, $0.value) }, uniquingKeysWith: { $1 })
    guard values["font-weight"] == "600" else { return nil }
    switch values["font-size"] {
    case "1.875em": return Line(type: .heading1)
    case "1.5em": return Line(type: .heading2)
    case "1.25em": return Line(type: .heading3)
    default: return nil
    }
  }

  private static func language(of tag: HTMLTagToken) -> String? {
    if let name = tag["data-language"] ?? tag["data-lang"], !name.isEmpty { return name.lowercased() }
    for name in tag.classes {
      let name = name.lowercased()
      for prefix in ["language-", "lang-", "highlight-source-", "brush:"] where name.hasPrefix(prefix) && name.count > prefix.count { return String(name.dropFirst(prefix.count)) }
    }
    return nil
  }

  private static func share(of tag: HTMLTagToken) -> Int? {
    guard let style = tag["style"] else { return nil }
    for (name, value) in HTMLEffect.declarations(in: style) {
      if name == "width", let percent = HTMLEffect.percent(value) { return Int((min(max(percent, 0), 100) * 10).rounded()) }
      if name == "flex-grow", let share = Int(value) { return share }
    }
    return nil
  }

  private mutating func addImage(_ tag: HTMLTagToken) {
    var address = tag.address("src") ?? ""
    if address.isEmpty || address.hasPrefix("data:"), let real = tag.address("data-src") ?? tag.address("data-original"), !real.isEmpty { address = real }
    guard !address.isEmpty else { return }
    let caption = (tag["alt"] ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let file = maker.file(at: address)
    if file == nil {
      // A picture without words that says so itself, and the dot mail programs count readers with, hold nothing to keep.
      if tag["alt"] == "" || ["0", "1"].contains(tag["width"]) || ["0", "1"].contains(tag["height"]) { return }
      if caption.count == 1, caption.first?.isEmoji ?? false { return add(caption) }
    }
    addPendingSpace()
    let count = frames[top].content.count
    frames[top].content.append(image: address, file: file, caption: RichText(caption), maker, style)
    if frames[top].content.count > count { frames[top].isLineStart = false }
    let width = HTMLEffect.percent(tag["width"]) ?? tag["style"].flatMap { style in HTMLEffect.percent(HTMLEffect.declarations(in: style).last { $0.name == "width" }?.value) }
    if let width { frames[top].content.changeLastBlock { $0.attributes.widthPermille = Int((width * 10).rounded()) } }
  }

  private mutating func addInput(_ tag: HTMLTagToken) {
    guard tag["type"]?.lowercased() == "checkbox" else { return }
    setChecked(tag["checked"] != nil)
  }

  /// A check box makes a to-do of the item or line it starts, and is a value in a table's cell.
  private mutating func setChecked(_ isChecked: Bool) {
    switch frames[top].kind {
    case .cell(var cell):
      cell.isChecked = isChecked
      frames[top].kind = .cell(cell)
      add(isChecked ? "☑" : "☐")
    case .holder(var block) where frames[top].takesText && frames[top].content.isEmpty && block.type.known?.isListItem ?? false:
      block.type = .known(.todo)
      block.isChecked = isChecked
      frames[top].kind = .holder(block)
    default:
      guard frames[top].content.isEmpty, let index = elements.lastIndex(where: { !$0.isInline }) else {
        add(isChecked ? "☑ " : "☐ ")
        return
      }
      elements[index].line = Line(type: .todo, isChecked: isChecked)
    }
  }

  private mutating func setIcon(_ icon: PageIcon, isOfPage: Bool) {
    if isOfPage {
      if document.icon == nil { document.icon = icon }
      return
    }
    for index in frames.indices.reversed() {
      guard case .holder(var block) = frames[index].kind else { continue }
      if block.type == .callout, block.attributes.icon == nil {
        block.attributes.icon = icon
        frames[index].kind = .holder(block)
      }
      return
    }
  }
}

// What each frame becomes when it ends.

extension HTMLBuilder {
  private mutating func closeFrame() {
    flush()
    let isToggleItem = elements.contains { $0.frame == top && $0.isToggleList }
    let frame = frames.removeLast()
    if !frame.anchors.isEmpty { openAnchors = frame.anchors }
    for index in elements.indices where elements[index].frame.map({ $0 > top }) ?? false { elements[index].frame = nil }
    switch frame.kind {
    case .root: frames.append(frame)
    case .holder(let block): close(block, frame, isToggleItem: isToggleItem)
    case .nested:
      if frames[top].children.isEmpty, case .holder = frames[top].kind { frames[top].children = frame.children } else { frames[top].children.nest(frame.children) }
      frames[top].takesText = false
    case .column(let share): frames[top].children.append(BlockBranch(maker.block(.column) { $0.attributes.columnPermille = share }, frame.children))
    case .columns:
      let columns = frame.children.filter { $0.block.type == .column }
      frames[top].children += frame.children.filter { $0.block.type != .column } + maker.columns(columns)
    case .code(let language): closeCode(frame.code, language)
    case .figure: close(figure: frame)
    case .table: close(tables.removeLast(), frame)
    case .cell(var cell):
      cell.branches = frame.children
      cell.options = frame.options
      if case .table = frames[top].kind { tables[tables.count - 1].add(cell) }
    case .bookmark(var block):
      let words = Self.flattened(frame.children).text.plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      if block.attributes.linkTitle == nil, !words.isEmpty, words != block.attributes.url { block.attributes.linkTitle = words }
      emit(BlockBranch(block))
    case .capture(let slot): deliver(frame, to: slot)
    }
  }

  private mutating func close(_ block: Block, _ frame: Frame, isToggleItem: Bool) {
    // Notion puts each toggle into a list item of its own.
    if isToggleItem, block.text.isEmpty, frame.children.count == 1, frame.children[0].block.type == .toggle || frame.children[0].block.attributes.isToggleable {
      frames[top].children.append(frame.children[0])
      return
    }
    var branch = BlockBranch(block, frame.children)
    if block.type == .callout, block.attributes.icon == nil, frame.takesIcon { MarkdownCallout.takeIcon(of: &branch) }
    emit(branch)
  }

  private mutating func closeCode(_ code: String, _ language: String?) {
    var text = code
    if text.hasSuffix("\n") { text.removeLast() }
    emit(BlockBranch(maker.block(.code, RichText(text)) { $0.attributes.language = language }))
  }

  private mutating func close(figure frame: Frame) {
    var children = frame.children
    let caption = Self.joined(frame.captions)
    if !caption.isEmpty {
      if let index = children.firstIndex(where: { [.image, .file, .bookmark, .table, .code].contains($0.block.type.known) }) {
        children[index].block.attributes.caption = caption
      } else {
        children.append(BlockBranch(maker.block(.paragraph, caption)))
      }
    }
    for child in children { emit(child) }
  }

  private mutating func deliver(_ frame: Frame, to slot: Slot) {
    let (text, blocks) = Self.flattened(frame.children)
    let words = text.plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    switch slot {
    case .title: if !words.isEmpty { document.title = words }
    case .summary: if !words.isEmpty { document.summary = words }
    case .icon(let isOfPage): if words.first?.isEmoji ?? false { setIcon(.emoji(words), isOfPage: isOfPage) } else { frames[top].content.append(words, style) }
    case .collectionTitle:
      emitUnusedTitle()
      collectionTitle = text
    case .caption:
      switch frames[top].kind {
      case .figure, .table: if !text.isEmpty { frames[top].captions.append(text) }
      default: if !text.isBlank { emit(BlockBranch(maker.block(.paragraph, text))) }
      }
      for block in blocks { emit(BlockBranch(block)) }
    case .toggleTitle:
      guard case .holder(var block) = frames[top].kind else { return }
      if let type = frame.children.first?.block.type, type.known?.isHeading ?? false {
        block.type = type
        block.attributes.isToggleable = true
      }
      block.text = text
      if block.attributes.color == nil { block.attributes.color = frame.children.first?.block.attributes.color }
      frames[top].kind = .holder(block)
      for block in blocks { emit(BlockBranch(block)) }
    case .option(let color):
      guard case .cell = frames[top].kind, !words.isEmpty else { return }
      if !frames[top].options.isEmpty { frames[top].content.append(", ") }
      frames[top].options.append(HTMLCell.Option(name: words, color: color))
      frames[top].content.append(words)
      frames[top].isLineStart = false
    case .bookmarkTitle, .bookmarkSummary:
      guard let index = frames.lastIndex(where: { if case .bookmark = $0.kind { true } else { false } }), case .bookmark(var block) = frames[index].kind, !words.isEmpty else {
        return
      }
      if case .bookmarkTitle = slot { block.attributes.linkTitle = words } else { block.attributes.linkSummary = words }
      frames[index].kind = .bookmark(block)
    }
  }

  private mutating func startTablePart(_ tag: HTMLTagToken, _ element: inout Element) {
    flush()
    guard case .table = frames[top].kind else { return }
    let index = tables.count - 1
    switch tag.tag {
    case .thead: tables[index].isInHead = true
    case .tbody, .tfoot: tables[index].isInHead = false
    case .tr: tables[index].startRow(tag)
    case .td, .th: element.frame = openFrame(.cell(HTMLCellDraft(tag, isInHead: tables[index].isInHead)))
    default: break
    }
  }

  private mutating func close(_ table: HTMLTableDraft, _ frame: Frame) {
    var table = table
    table.caption = Self.joined(frame.captions)
    if case .cell(var cell) = frames[top].kind {
      cell.holdsTable = true
      frames[top].kind = .cell(cell)
    }
    // Text between a table's tags is shown before it.
    for stray in frame.children { emit(stray) }
    if table.isForLayout {
      for branch in table.rows.joined().flatMap(\.branches) { emit(branch) }
      return
    }
    let result = table.made(with: maker)
    if let data = result.data { document.tables.append(data) }
    blockCount += result.block?.children.count ?? 0
    if let block = result.block { emit(block) }
    for block in result.attachments { emit(BlockBranch(block)) }
  }
}
