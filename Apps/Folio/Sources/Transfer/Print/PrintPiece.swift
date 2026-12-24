import CoreGraphics

/// The room that is left on a sheet.
nonisolated struct SheetCut {
  var room: CGFloat
  /// Whether the sheet is empty so far: then something has to go on it, however large it is.
  var isForced = false
  /// What is no taller than this goes to the next sheet as a whole rather than onto two.
  var whole: CGFloat = 0

  /// Sums of the same heights differ in their last digits.
  func fits(_ height: CGFloat) -> Bool { height <= room + 0.01 }
  func keeps(_ height: CGFloat) -> Bool { !isForced && height <= whole && !fits(height) }
}

nonisolated struct SheetPart {
  var marks: [SheetMark]
  var height: CGFloat
  /// What goes on the next sheet.
  var rest: (any PrintPiece)?
}

/// Something that takes room on sheets. Its marks have their place across the sheet already; how far down they are is known once it is cut.
nonisolated protocol PrintPiece: Sendable {
  /// All of it, as if a sheet had no end.
  var height: CGFloat { get }
  /// What of it goes into the room; nil when nothing does.
  func cut(_ cut: SheetCut) -> SheetPart?
}

/// Never on two sheets.
nonisolated struct SolidPiece: PrintPiece {
  let marks: [SheetMark]
  let height: CGFloat

  func cut(_ cut: SheetCut) -> SheetPart? { cut.fits(height) || cut.isForced ? SheetPart(marks: marks, height: height) : nil }
}

/// Lines of words. Neither the first nor the last of several stands on a sheet alone.
nonisolated struct TextPiece: PrintPiece {
  let paragraph: PrintParagraph
  let lines: ArraySlice<PrintLine>
  let x: CGFloat
  let width: CGFloat
  let height: CGFloat

  init(_ paragraph: PrintParagraph, lines: ArraySlice<PrintLine>, x: CGFloat, width: CGFloat) {
    self.paragraph = paragraph
    self.lines = lines
    self.x = x
    self.width = width
    height = lines.reduce(0) { $0 + $1.height } + paragraph.leading * CGFloat(max(lines.count - 1, 0))
  }

  func cut(_ cut: SheetCut) -> SheetPart? {
    guard !cut.fits(height) else { return SheetPart(marks: marks, height: height) }
    var fitting = min(count(in: cut.room), lines.count - 2)
    if fitting < 2 { fitting = cut.isForced ? min(max(count(in: cut.room), 1), lines.count) : 0 }
    guard fitting > 0 else { return nil }
    let taken = TextPiece(paragraph, lines: lines.prefix(fitting), x: x, width: width)
    let rest = lines.dropFirst(fitting)
    return SheetPart(marks: taken.marks, height: taken.height, rest: rest.isEmpty ? nil : TextPiece(paragraph, lines: rest, x: x, width: width))
  }

  /// As many lines as there is room for, whatever is left alone.
  func parted(in room: CGFloat, isForced: Bool) -> (taken: TextPiece, rest: TextPiece?)? {
    let fitting = min(max(count(in: room), isForced ? 1 : 0), lines.count)
    guard fitting > 0 else { return nil }
    let rest = lines.dropFirst(fitting)
    return (TextPiece(paragraph, lines: lines.prefix(fitting), x: x, width: width), rest.isEmpty ? nil : TextPiece(paragraph, lines: rest, x: x, width: width))
  }

  private func count(in room: CGFloat) -> Int {
    var y: CGFloat = 0
    var count = 0
    for line in lines {
      y += line.height + (count == 0 ? 0 : paragraph.leading)
      guard y <= room + 0.01 else { break }
      count += 1
    }
    return count
  }

  var marks: [SheetMark] {
    var y: CGFloat = 0
    return lines.map { line in
      defer { y += line.height + paragraph.leading }
      return SheetMark(.line(paragraph, line), CGRect(x: x, y: y, width: width, height: line.height))
    }
  }
}

/// Pieces below one another.
nonisolated struct StackPiece: PrintPiece {
  struct Item: Sendable {
    var piece: any PrintPiece
    /// The room above it, none at the top of a sheet.
    var gap: CGFloat = 0
    /// Must not be the last on a sheet.
    var holds = false
  }

  var items: ArraySlice<Item> = []

  init(_ items: [Item] = []) { self.items = items[...] }

  private init(rest items: ArraySlice<Item>) { self.items = items }

  var height: CGFloat { items.reduce(0) { $0 + $1.piece.height + ($0 == 0 ? 0 : $1.gap) } }

  mutating func add(_ piece: any PrintPiece, gap: CGFloat = 0, holds: Bool = false) { items.append(Item(piece: piece, gap: gap, holds: holds)) }

  func cut(_ cut: SheetCut) -> SheetPart? {
    var marks: [SheetMark] = []
    var y: CGFloat = 0
    /// Where each item that is placed as a whole ends, for going back to it.
    var ends: [(marks: Int, y: CGFloat)] = []
    for index in items.indices {
      let top = y == 0 ? 0 : y + items[index].gap
      let room = SheetCut(room: cut.room - top, isForced: cut.isForced && y == 0, whole: cut.whole)
      guard let part = room.room > 0 || room.isForced ? items[index].piece.cut(room) : nil else {
        return stopped(before: index, cut: cut, marks: marks, ends: ends)
      }
      marks += part.marks.map { $0.moved(down: top) }
      y = top + part.height
      if let rest = part.rest {
        let next = [Item(piece: rest, holds: items[index].holds)] + items[(index + 1)...]
        return SheetPart(marks: marks, height: y, rest: StackPiece(next))
      }
      ends.append((marks.count, y))
    }
    return SheetPart(marks: marks, height: y)
  }

  /// Ends the sheet before an item, and before what must stay with it.
  private func stopped(before index: Int, cut: SheetCut, marks: [SheetMark], ends: [(marks: Int, y: CGFloat)]) -> SheetPart? {
    var stop = index
    while stop > items.startIndex, items[stop - 1].holds { stop -= 1 }
    if stop == items.startIndex {
      guard cut.isForced else { return nil }
      stop = index
    }
    guard stop > items.startIndex else { return nil }
    let end = ends[stop - items.startIndex - 1]
    return SheetPart(marks: Array(marks.prefix(end.marks)), height: end.y, rest: StackPiece(rest: items[stop...]))
  }
}

/// A piece with something beside its first lines: the sign of a list item, an icon, the place a link leads to.
nonisolated struct AsidePiece: PrintPiece {
  let marks: [SheetMark]
  var side: CGFloat = 0
  let piece: any PrintPiece

  var height: CGFloat { max(side, piece.height) }

  func cut(_ cut: SheetCut) -> SheetPart? {
    guard cut.fits(side) || cut.isForced, var part = piece.cut(cut) else { return nil }
    part.marks = marks + part.marks
    if part.rest == nil { part.height = max(part.height, side) }
    return part
  }
}

/// A piece in a box, or beside a bar, which goes on with it from sheet to sheet.
nonisolated struct FramedPiece: PrintPiece {
  let grounds: [SheetMark]
  var padding: CGFloat = 0
  let piece: any PrintPiece

  var height: CGFloat { piece.height + padding * 2 }

  func cut(_ cut: SheetCut) -> SheetPart? {
    if cut.keeps(height) { return nil }
    let inner = SheetCut(room: cut.room - padding * 2, isForced: cut.isForced, whole: cut.whole)
    guard inner.room > 0 || inner.isForced, let part = piece.cut(inner) else { return nil }
    let height = part.height + padding * 2
    let grounds = self.grounds.map { SheetMark($0.shape, CGRect(x: $0.frame.minX, y: 0, width: $0.frame.width, height: height)) }
    return SheetPart(
      marks: grounds + part.marks.map { $0.moved(down: padding) }, height: height, rest: part.rest.map { FramedPiece(grounds: self.grounds, padding: padding, piece: $0) })
  }
}

/// Columns, each of which goes on by itself on the next sheet.
nonisolated struct ColumnsPiece: PrintPiece {
  let columns: [any PrintPiece]

  var height: CGFloat { columns.map(\.height).max() ?? 0 }

  func cut(_ cut: SheetCut) -> SheetPart? {
    if cut.keeps(height) { return nil }
    let parts = columns.map { $0.cut(cut) }
    guard cut.fits(height) || parts.contains(where: { ($0?.height ?? 0) > 0 }) else { return nil }
    let rests: [any PrintPiece] = zip(columns, parts).map { column, part in part.map { $0.rest ?? SolidPiece(marks: [], height: 0) } ?? column }
    let isWhole = parts.allSatisfy { $0.map { $0.rest == nil } == true }
    return SheetPart(
      marks: parts.flatMap { $0?.marks ?? [] }, height: parts.compactMap { $0?.height }.max() ?? 0, rest: isWhole ? nil : ColumnsPiece(columns: rests))
  }
}
