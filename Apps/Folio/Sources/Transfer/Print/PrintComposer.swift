import CoreGraphics
import FolioCore
import Foundation
import ShadowDesignSystem
import ShadowSync

/// What a print document says beside the owner's words.
nonisolated struct PrintWords: Hashable, Sendable {
  var contents: String
  var tags: String
  var created: String
  var edited: String
}

/// Turns the blocks of a document into pieces that can be cut into sheets.
nonisolated struct PrintComposer {
  /// The room something has across the sheet.
  struct Room: Hashable {
    /// What is nested in much else still has room for a word or two.
    private static let least: CGFloat = 24

    var x: CGFloat
    var width: CGFloat

    func inset(_ distance: CGFloat, atRight: Bool) -> Room {
      let distance = min(distance, max(width - Self.least, 0))
      return Room(x: atRight ? x : x + distance, width: width - distance)
    }

    func padded(_ padding: CGFloat) -> Room {
      let padding = min(padding, max((width - Self.least) / 2, 0))
      return Room(x: x + padding, width: width - padding * 2)
    }

    /// A band at one end of the room.
    func edge(_ band: CGFloat, atRight: Bool) -> Room { Room(x: atRight ? x + width - band : x, width: band) }
  }

  let size: CGSize
  let measure: any PrintMeasuring
  /// In pixels, of the pictures that can be drawn.
  let pictures: [BlobID: CGSize]
  let words: PrintWords
  let locale: Locale
  /// Whether columns and tables begin at the right.
  let isMirrored: Bool

  init(size: CGSize, language: String?, measure: any PrintMeasuring, pictures: [BlobID: CGSize], words: PrintWords, locale: Locale) {
    self.size = size
    self.measure = measure
    self.pictures = pictures
    self.words = words
    self.locale = locale
    isMirrored = language.map { Locale.Language(identifier: $0).characterDirection == .rightToLeft } ?? false
  }

  var room: Room { Room(x: 0, width: size.width) }

  func page(_ page: PrintPage) -> StackPiece {
    let type = PrintType(font: page.font, isSmall: page.usesSmallText)
    var stack = StackPiece()
    if let cover = cover(page.cover) { stack.add(cover, holds: true) }
    if let icon = page.icon, let mark = self.icon(icon, side: 30, in: room, atRight: isRightToLeft(page.title), y: 0) {
      stack.add(SolidPiece(marks: [mark], height: 30), gap: 14, holds: true)
    }
    stack.add(text(page.title, type.title, in: room), gap: stack.items.isEmpty ? 0 : 10, holds: true)
    if !page.summary.isEmpty { stack.add(text(page.summary, type.summary, in: room), gap: 6, holds: true) }
    let details = self.details(of: page, type)
    for (index, detail) in details.enumerated() { stack.add(detail, gap: index == 0 ? 12 : 4) }
    if !details.isEmpty { stack.add(rule, gap: 12) }
    if let first = stack.items.first {
      stack.items[stack.items.startIndex].piece = AsidePiece(marks: [SheetMark(.place(.page(page.id)), CGRect(x: 0, y: 0, width: size.width, height: 0))], piece: first.piece)
    }
    for (index, item) in blocks(page.blocks, in: room, type).items.enumerated() {
      stack.add(item.piece, gap: index == 0 ? max(item.gap, 16) : item.gap, holds: item.holds)
    }
    return stack
  }

  func contents(title: String, entries: [PrintEntry]) -> StackPiece {
    let type = PrintType()
    var stack = StackPiece()
    stack.add(text(title, type.title, in: room), holds: true)
    stack.add(text(words.contents, type.heading(2), in: room), gap: 18, holds: true)
    for (index, item) in lines(of: entries, in: room, type).items.enumerated() { stack.add(item.piece, gap: index == 0 ? 10 : item.gap, holds: item.holds) }
    return stack
  }

  /// The line below the words of a sheet.
  func footer(number: Int, title: String?) -> [SheetMark] {
    let look = PrintLook(face: PrintFace(size: 8.5, design: .digits), ink: PrintInk(.textSecondary), role: .caption)
    let band = room.edge(48, atRight: !isMirrored)
    let end = PrintParagraph([look.run(number.formatted(.number.grouping(.never).locale(locale)))], face: look.face, side: .end, isRightToLeft: isMirrored, role: .caption)
    let y = size.height + 14
    var marks = text(end, in: band).marks.map { $0.moved(down: y) }
    if let title, !title.isEmpty {
      let space = room.inset(60, atRight: !isMirrored)
      marks += oneLine(title, look, in: space).marks.map { $0.moved(down: y) }
    }
    return marks
  }

  func blocks(_ blocks: [PrintBlock], in room: Room, _ type: PrintType) -> StackPiece {
    var stack = StackPiece()
    var last: PrintBlock?
    for block in blocks where !Task.isCancelled {
      let isRight = isRightToLeft(words(of: block))
      let room = room.inset(CGFloat(block.indent) * type.size * 1.8, atRight: isRight)
      var piece = self.piece(block, in: room, type, isRight: isRight)
      if let anchor = block.anchor {
        piece = AsidePiece(marks: [SheetMark(.place(.block(anchor)), CGRect(x: room.x, y: 0, width: room.width, height: 0))], piece: piece)
      }
      stack.add(piece, gap: Self.gap(from: last, to: block) * type.size / 11, holds: block.keepsWithNext)
      last = block
    }
    return stack
  }

  private func piece(_ block: PrintBlock, in room: Room, _ type: PrintType, isRight: Bool) -> any PrintPiece {
    let look = type.body.with(color: block.color)
    switch block.content {
    case .paragraph(let words): return text(words, look, in: room, isRight: isRight)
    case .heading(let words, let level): return text(words, type.heading(level).with(color: block.color), in: room, isRight: isRight)
    case .item(let words, let marker): return item(words, marker, look, in: room, isRight: isRight)
    case .quote(let words, let inside):
      let bar = room.edge(2.5, atRight: isRight)
      let ink = block.color.map { PrintInk(FolioPalette.token($0)) } ?? PrintInk(.borderStrong)
      let inner = holder(words, inside, look, in: room.inset(type.size * 1.3, atRight: isRight), type, isRight: isRight)
      return FramedPiece(grounds: [SheetMark(.ground(ink, radius: 1), CGRect(x: bar.x, y: 0, width: bar.width, height: 0))], piece: inner)
    case .callout(let words, let icon, let color, let inside): return callout(words, icon, color, inside, in: room, type, isRight: isRight)
    case .code(let code, let language, let caption): return self.code(code, language, caption, in: room, type)
    case .divider: return rule
    case .picture(let file, let width, let alignment, let caption, let link): return picture(file, width, alignment, caption, link, in: room, type)
    case .file(let file, let caption): return self.file(file, caption, in: room, type)
    case .bookmark(let url, let title, let summary, let caption): return bookmark(url, title, summary, caption, in: room, type)
    case .pageLink(let title, let icon, let link):
      var name = type.body.run(title)
      (name.face.weight, name.link, name.isUnderlined) = (.semibold, link, link != nil)
      let words = text(PrintParagraph([name], face: name.face, isRightToLeft: isRight, leading: type.size * 0.24), in: room.inset(type.size * 1.8, atRight: isRight))
      let mark = self.icon(icon ?? .symbol("doc.text", nil), side: type.size * 1.25, in: room, atRight: isRight, y: 0)
      return AsidePiece(marks: mark.map { [$0] } ?? [], side: type.size * 1.25, piece: words)
    case .table(let table): return self.table(table, in: room, type)
    case .columns(let columns): return self.columns(columns, in: room, type)
    case .contents(let entries): return lines(of: entries, in: room, type)
    }
  }

  private func item(_ words: PrintText, _ marker: PrintBlock.Marker, _ look: PrintLook, in room: Room, isRight: Bool) -> any PrintPiece {
    var look = look
    let size = look.face.size
    var gutter = size * 1.8
    if case .checkbox(true) = marker { look.isDone = true }
    if case .number(let number) = marker {
      var digits = look
      if digits.face.design == .plain { digits.face.design = .digits }
      let sign = PrintParagraph([digits.run(number + ".")], face: look.face, side: .end, isRightToLeft: isRight)
      let lines = measure.lines(of: sign, in: .infinity)
      let width = (lines.first?.width ?? 0) + 0.5
      gutter = max(gutter, width + size * 0.45)
      let words = text(words, look, in: room.inset(gutter, atRight: isRight), isRight: isRight)
      let band = room.edge(gutter - size * 0.45, atRight: isRight)
      let shift = max((words.lines.first?.ascent ?? 0) - (lines.first?.ascent ?? 0), 0)
      return AsidePiece(marks: TextPiece(sign, lines: lines.prefix(1), x: band.x, width: band.width).marks.map { $0.moved(down: shift) }, piece: words)
    }
    let words = text(words, look, in: room.inset(gutter, atRight: isRight), isRight: isRight)
    let baseline = words.lines.first?.ascent ?? size
    let (shape, side): (SheetMark.Shape, CGFloat) =
      switch marker {
      case .bullet(let level): (.bullet(level: level, look.ink), size * 0.36)
      case .checkbox(let isOn): (.checkbox(isOn: isOn), size * 0.92)
      case .toggle, .number: (.disclosure(PrintInk(.textSecondary)), size * 0.62)
      }
    // In the middle of a small letter's height for a bullet, and of a capital's for the others.
    let center = if case .bullet = marker { baseline - size * 0.27 } else { baseline - size * 0.35 }
    let band = room.edge(gutter - size * 0.55, atRight: isRight)
    let x = if case .bullet = marker { band.x + (band.width - side) / 2 } else { isRight ? band.x + band.width - side : band.x }
    return AsidePiece(marks: [SheetMark(shape, CGRect(x: x, y: center - side / 2, width: side, height: side))], piece: words)
  }

  /// The words of a quote or a callout with what is nested in it.
  private func holder(_ words: PrintText, _ inside: [PrintBlock], _ look: PrintLook, in room: Room, _ type: PrintType, isRight: Bool) -> StackPiece {
    var stack = StackPiece()
    if !words.isEmpty || inside.isEmpty { stack.add(text(words, look, in: room, isRight: isRight)) }
    for item in blocks(inside, in: room, type).items { stack.add(item.piece, gap: stack.items.isEmpty ? 0 : max(item.gap, type.size * 0.55), holds: item.holds) }
    return stack
  }

  private func callout(_ words: PrintText, _ icon: PageIcon?, _ color: FolioColor?, _ inside: [PrintBlock], in room: Room, _ type: PrintType, isRight: Bool) -> any PrintPiece {
    let padding = type.size * 0.85
    let inner = room.padded(padding)
    let side = type.size * 1.35
    let held = holder(words, inside, type.body, in: inner.inset(side + type.size * 0.65, atRight: isRight), type, isRight: isRight)
    let mark = self.icon(icon ?? .symbol("lightbulb", nil), side: side, in: inner, atRight: isRight, y: 0)
    let ground = SheetMark(.ground(PrintInk(FolioPalette.token(color), opacity: FolioPalette.tintOpacity), radius: 6), CGRect(x: room.x, y: 0, width: room.width, height: 0))
    return FramedPiece(grounds: [ground], padding: padding, piece: AsidePiece(marks: mark.map { [$0] } ?? [], side: side, piece: held))
  }

  private func code(_ code: String, _ language: String?, _ caption: PrintText, in room: Room, _ type: PrintType) -> any PrintPiece {
    let padding = type.size * 0.8
    let inner = room.padded(padding)
    var stack = StackPiece()
    if let language, !language.isEmpty { stack.add(text(language, type.caption, in: inner, isRight: false), holds: true) }
    let look = type.code
    let words = PrintParagraph([look.run(Self.expandingTabs(code))], face: look.face, leading: look.face.size * look.leading, role: .code)
    stack.add(text(words, in: inner), gap: 4)
    let ground = SheetMark(.ground(PrintInk(.surfaceWell), radius: 6), CGRect(x: room.x, y: 0, width: room.width, height: 0))
    return captioned(FramedPiece(grounds: [ground], padding: padding, piece: stack), caption, in: room, type)
  }

  private func picture(
    _ file: FileReference, _ width: Int?, _ alignment: BlockAlignment, _ caption: PrintText, _ link: PrintLink?, in room: Room, _ type: PrintType
  ) -> any PrintPiece {
    guard let pixels = pictures[file.blob], pixels.width > 0, pixels.height > 0 else {
      return captioned(card(symbol: "photo", name: file.name, detail: nil, link: link, in: room, type), caption, in: room, type)
    }
    // A picture is at least 144 dots to the inch, unless the owner made it wider.
    let wished = width.map { room.width * CGFloat($0) / 1000 } ?? min(room.width, pixels.width / 2)
    let scale = min(wished / pixels.width, size.height * 0.78 / pixels.height)
    let frame = CGRect(x: 0, y: 0, width: pixels.width * scale, height: pixels.height * scale)
    let spare = room.width - frame.width
    let shift =
      switch alignment {
      case .leading: isMirrored ? spare : 0
      case .center: spare / 2
      case .trailing: isMirrored ? 0 : spare
      }
    let placed = frame.offsetBy(dx: room.x + shift, dy: 0)
    var marks = [SheetMark(.picture(file.blob, name: caption.isEmpty ? file.name : caption.plain, offset: nil, radius: 4), placed)]
    if let link { marks.append(SheetMark(.link(link), placed)) }
    return captioned(SolidPiece(marks: marks, height: frame.height), caption, in: room, type)
  }

  private func file(_ file: FileReference, _ caption: PrintText, in room: Room, _ type: PrintType) -> any PrintPiece {
    let bytes = file.bytes > 0 ? file.bytes.formatted(.byteCount(style: .file).locale(locale)) : nil
    return captioned(card(symbol: "paperclip", name: file.name, detail: bytes, link: nil, in: room, type), caption, in: room, type)
  }

  private func bookmark(_ url: String, _ title: String, _ summary: String, _ caption: PrintText, in room: Room, _ type: PrintType) -> any PrintPiece {
    let padding = type.size * 0.8
    let inner = room.padded(padding)
    let link = PrintLink.address(url)
    var stack = StackPiece()
    if !title.isEmpty {
      var run = type.body.run(title)
      (run.face.weight, run.link) = (.semibold, link)
      stack.add(text(PrintParagraph([run], face: run.face, isRightToLeft: isRightToLeft(title), leading: type.size * 0.2), in: inner))
    }
    if !summary.isEmpty { stack.add(text(summary, type.caption, in: inner), gap: 3) }
    var address = type.caption.run(url)
    (address.ink, address.link) = (PrintInk(.accentText), link)
    stack.add(text(PrintParagraph([address], face: address.face, leading: type.size * 0.15), in: inner), gap: 3)
    return captioned(FramedPiece(grounds: [border(in: room)], padding: padding, piece: stack), caption, in: room, type)
  }

  private func card(symbol: String, name: String, detail: String?, link: PrintLink?, in room: Room, _ type: PrintType) -> any PrintPiece {
    let padding = type.size * 0.7
    let isRight = isRightToLeft(name)
    let inner = room.padded(padding)
    var stack = StackPiece()
    var run = type.body.run(name)
    run.link = link
    stack.add(text(PrintParagraph([run], face: run.face, isRightToLeft: isRight, leading: type.size * 0.2), in: inner.inset(type.size * 2, atRight: isRight)))
    if let detail { stack.add(text(detail, type.caption, in: inner.inset(type.size * 2, atRight: isRight), isRight: isRight), gap: 2) }
    let mark = icon(.symbol(symbol, nil), side: type.size * 1.4, in: inner, atRight: isRight, y: 0)
    return FramedPiece(grounds: [border(in: room)], padding: padding, piece: AsidePiece(marks: mark.map { [$0] } ?? [], side: type.size * 1.4, piece: stack))
  }

  private func columns(_ columns: [PrintColumn], in room: Room, _ type: PrintType) -> any PrintPiece {
    let gap = type.size * 1.6
    let width = room.width - gap * CGFloat(max(columns.count - 1, 0))
    let widths = columns.map { width * CGFloat($0.share) / 1000 }
    guard let narrowest = widths.min(), narrowest >= type.size * 7 else {
      var stack = StackPiece()
      for column in columns { for item in blocks(column.blocks, in: room, type).items { stack.add(item.piece, gap: max(item.gap, type.size * 0.6), holds: item.holds) } }
      return stack
    }
    var x = isMirrored ? room.x + room.width : room.x
    let pieces = zip(columns, widths).map { column, width in
      if isMirrored { x -= width }
      defer { x += isMirrored ? -gap : width + gap }
      return blocks(column.blocks, in: Room(x: x, width: width), type)
    }
    return ColumnsPiece(columns: pieces)
  }

  /// A table of contents: names that lead to their place, with the number of its sheet.
  private func lines(of entries: [PrintEntry], in room: Room, _ type: PrintType) -> StackPiece {
    var stack = StackPiece()
    for entry in entries {
      let isRight = isRightToLeft(entry.title)
      var look = entry.isPage ? type.body : type.caption
      if entry.isPage { look.face.weight = .semibold }
      look.role = .text
      let band = room.edge(type.size * 2.8, atRight: !isRight)
      let names = room.inset(band.width + type.size, atRight: !isRight).inset(CGFloat(entry.depth) * type.size * 1.2, atRight: isRight)
      let title = text(entry.title, look, in: names, isRight: isRight)
      let line = title.lines.first?.height ?? look.face.size
      let face = PrintFace(size: look.face.size, design: .digits)
      let marks = [
        SheetMark(.number(of: entry.place, face, PrintInk(.textSecondary), side: isRight ? .start : .end), CGRect(x: band.x, y: 0, width: band.width, height: line)),
        SheetMark(.link(.place(entry.place)), CGRect(x: room.x, y: 0, width: room.width, height: title.height)),
      ]
      stack.add(AsidePiece(marks: marks, piece: title), gap: type.size * (entry.isPage ? 0.7 : 0.4))
    }
    return stack
  }

  func text(_ words: PrintText, _ look: PrintLook, in room: Room, isRight: Bool? = nil) -> TextPiece {
    let isRight = isRight ?? isRightToLeft(words.plain)
    let paragraph = PrintParagraph(words.spans.map(look.run), face: look.face, side: look.side, isRightToLeft: isRight, leading: look.face.size * look.leading, role: look.role)
    return text(paragraph, in: room)
  }

  func text(_ words: String, _ look: PrintLook, in room: Room, isRight: Bool? = nil) -> TextPiece {
    let isRight = isRight ?? isRightToLeft(words)
    return text(PrintParagraph([look.run(words)], face: look.face, side: look.side, isRightToLeft: isRight, leading: look.face.size * look.leading, role: look.role), in: room)
  }

  func text(_ paragraph: PrintParagraph, in room: Room) -> TextPiece {
    TextPiece(paragraph, lines: measure.lines(of: paragraph, in: room.width)[...], x: room.x, width: room.width)
  }

  func isRightToLeft(_ text: String) -> Bool { TextDirection.isRightToLeft(text) ?? isMirrored }

  func captioned(_ piece: any PrintPiece, _ caption: PrintText, in room: Room, _ type: PrintType) -> any PrintPiece {
    guard !caption.isEmpty else { return piece }
    var stack = StackPiece()
    stack.add(piece, holds: true)
    stack.add(text(caption, type.caption, in: room), gap: 4)
    return stack
  }

  private var rule: SolidPiece {
    SolidPiece(marks: [SheetMark(.ground(PrintInk(.borderDefault), radius: 0), CGRect(x: 0, y: 0, width: size.width, height: 0.75))], height: 0.75)
  }

  private func border(in room: Room) -> SheetMark { SheetMark(.border(PrintInk(.borderDefault), radius: 5), CGRect(x: room.x, y: 0, width: room.width, height: 0)) }

  private func cover(_ cover: PageCover?) -> SolidPiece? {
    let frame = CGRect(x: 0, y: 0, width: size.width, height: min(size.height * 0.16, 118))
    switch cover {
    case .color(let color): return SolidPiece(marks: [SheetMark(.ground(PrintInk(FolioPalette.cover(color).ground), radius: 6), frame)], height: frame.height)
    case .image(let file, let offset):
      guard pictures[file.blob] != nil else { return nil }
      return SolidPiece(marks: [SheetMark(.picture(file.blob, name: file.name, offset: offset, radius: 6), frame)], height: frame.height)
    case nil: return nil
    }
  }

  private func icon(_ icon: PageIcon, side: CGFloat, in room: Room, atRight: Bool, y: CGFloat) -> SheetMark? {
    let band = room.edge(side, atRight: atRight)
    let frame = CGRect(x: band.x, y: y, width: side, height: side)
    switch icon {
    case .emoji(let text): return SheetMark(.emoji(text), frame)
    case .symbol(let name, let color): return SheetMark(.symbol(name, color.map { PrintInk(FolioPalette.token($0)) } ?? PrintInk(.textSecondary)), frame)
    case .image(let blob): return pictures[blob] == nil ? nil : SheetMark(.picture(blob, name: "", offset: 500, radius: side / 5), frame)
    }
  }

  /// The tags, values and times of a page, each beside its name.
  private func details(of page: PrintPage, _ type: PrintType) -> [any PrintPiece] {
    var values = type.body
    values.face.size = type.size * 0.9
    var rows: [(name: String, value: PrintParagraph)] = []
    if !page.tags.isEmpty {
      let runs = page.tags.flatMap { tag in
        var run = values.run("\u{00A0}\(tag.name)\u{00A0}")
        run.ground = PrintInk(FolioPalette.token(tag.color), opacity: FolioPalette.tintOpacity * 1.5)
        return [run, values.run("  ")]
      }
      rows.append((words.tags, PrintParagraph(runs, face: values.face, isRightToLeft: isRightToLeft(page.tags[0].name), leading: values.face.size * 0.35)))
    }
    rows += page.properties.map { property in
      let isRight = isRightToLeft(property.value.plain)
      return (property.name, PrintParagraph(property.value.spans.map(values.run), face: values.face, isRightToLeft: isRight, leading: values.face.size * 0.24))
    }
    for (name, time) in [(words.created, page.created), (words.edited, page.edited)] where !time.isEmpty {
      rows.append((name, PrintParagraph([values.run(time)], face: values.face, isRightToLeft: isRightToLeft(time))))
    }
    var look = values
    look.ink = PrintInk(.textSecondary)
    let names = rows.map { PrintParagraph([look.run($0.name)], face: look.face, isRightToLeft: isMirrored, leading: look.face.size * 0.12) }
    let widest = names.map { measure.lines(of: $0, in: .infinity).first?.width ?? 0 }.max() ?? 0
    let band = room.edge(min(widest + 1, size.width * 0.3), atRight: isMirrored)
    return zip(rows, names).map { row, name in
      let label = text(name, in: band)
      return AsidePiece(marks: label.marks, side: label.height, piece: text(row.value, in: room.inset(band.width + 14, atRight: isMirrored)))
    }
  }

  private func oneLine(_ title: String, _ look: PrintLook, in room: Room) -> TextPiece {
    let isRight = isRightToLeft(title)
    func paragraph(_ text: String) -> PrintParagraph { PrintParagraph([look.run(text)], face: look.face, isRightToLeft: isRight, role: look.role) }
    let whole = paragraph(title.replacing("\n", with: " "))
    let lines = measure.lines(of: whole, in: room.width)
    guard lines.count > 1, let first = lines.first else { return TextPiece(whole, lines: lines[...], x: room.x, width: room.width) }
    let units = Array(whole.text.utf16.prefix(max(first.range.upperBound - 2, 0)))
    let short = paragraph(String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines) + "…")
    return TextPiece(short, lines: measure.lines(of: short, in: .infinity).prefix(1), x: room.x, width: room.width)
  }

  private func words(of block: PrintBlock) -> String {
    switch block.content {
    case .paragraph(let words), .heading(let words, _), .item(let words, _), .callout(let words, _, _, _), .quote(let words, _): words.plain
    case .pageLink(let title, _, _): title
    case .code, .divider, .picture, .file, .bookmark, .table, .columns, .contents: ""
    }
  }

  /// Points above a block when the words have 11.
  static func gap(from last: PrintBlock?, to next: PrintBlock) -> CGFloat {
    guard let last else { return 0 }
    if case .item = last.content, case .item = next.content { return 3.5 }
    return max(room(around: last.content).below, room(around: next.content).above)
  }

  private static func room(around content: PrintBlock.Content) -> (above: CGFloat, below: CGFloat) {
    switch content {
    case .heading(_, let level): level == 1 ? (20, 7) : level == 2 ? (16, 6) : (12, 5)
    case .paragraph, .item, .pageLink: (6, 6)
    case .quote, .contents: (8, 8)
    case .divider: (11, 11)
    case .callout, .code, .picture, .file, .bookmark, .table, .columns: (10, 10)
    }
  }

  /// Every tab as the spaces it takes up, since a sheet has no tab stops.
  static func expandingTabs(_ code: String) -> String {
    guard code.contains("\t") else { return code }
    var text = ""
    var column = 0
    for character in code {
      switch character {
      case "\t":
        let spaces = CodeIndent.width - column % CodeIndent.width
        text += String(repeating: " ", count: spaces)
        column += spaces
      case "\n", "\r\n":
        text.append(character)
        column = 0
      default:
        text.append(character)
        column += 1
      }
    }
    return text
  }
}
