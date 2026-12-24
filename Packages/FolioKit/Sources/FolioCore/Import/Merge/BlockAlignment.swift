import Foundation
import ShadowSync

/// Finds the blocks of a page in what its file says of them, which has the same ones in the same order, only poorer.
struct BlockAlignment {
  /// What a block shows, the same for both sides. A text that names a date can say anything and has none.
  private struct Key: Hashable {
    var type: BlockType
    var words: String
    var file: BlobID?
    var page: PageID?
    var columns: Int
  }

  /// More blocks than this between two that were found are not compared with one another.
  private static let longestGap = 2_000
  private static let mostChanges = 4_096
  private static let attached: [BlockType] = [.image, .file]

  let isPage: (PageID) -> Bool
  let files: Set<BlobID>

  /// What stands in the file for each block: one, several for a block that shows something from elsewhere, none for one there is nothing to write of. Nil for a block that
  /// is not found.
  func places(of own: [BlockBranch], in told: [BlockBranch]) -> [Range<Int>?] {
    var numbers = [Key: Int]()
    var odd = 0
    func number(_ branch: BlockBranch) -> Int {
      guard let key = key(of: branch) else {
        odd -= 1
        return odd
      }
      if let known = numbers[key] { return known }
      numbers[key] = numbers.count
      return numbers.count - 1
    }
    let keys = (own.map(number), told.map(number))
    let runs = EditScript.runs(keys.0, keys.1, limit: Self.mostChanges) ?? [EditScript.Run(old: own.indices, new: told.indices, isSame: false)]
    var places = [Range<Int>?](repeating: nil, count: own.count)
    for run in runs {
      if run.isSame { for (index, line) in zip(run.old, run.new) { places[index] = line..<(line + 1) } } else { fill(run.old, run.new, own, told, &places) }
    }
    return places
  }

  private func fill(_ left: Range<Int>, _ right: Range<Int>, _ own: [BlockBranch], _ told: [BlockBranch], _ places: inout [Range<Int>?]) {
    let isShort = right.count <= Self.longestGap
    var next = right.lowerBound
    for index in left {
      let branch = own[index]
      if isSilent(branch) {
        places[index] = next..<next
      } else if branch.block.isElsewhere(files) {
        let end = isShort ? end(of: index, in: left, from: next, to: right.upperBound, own, told) : next
        places[index] = next..<end
        next = end
      } else if isShort, let line = (next..<right.upperBound).first(where: { isSame(branch, told[$0]) }) {
        places[index] = line..<(line + 1)
        next = line + 1
      }
    }
  }

  /// What is shown from elsewhere goes on to the next block that is the page's own. A view beside another one is told by its table.
  private func end(of index: Int, in left: Range<Int>, from start: Int, to limit: Int, _ own: [BlockBranch], _ told: [BlockBranch]) -> Int {
    let rest = left.suffix(from: index + 1).filter { !isSilent(own[$0]) }
    if own[index].block.type.known.map(Self.attached.contains) ?? false {
      // Its caption or its name, unless even that is gone.
      return start < limit && !(rest.first.map { isSame(own[$0], told[start]) } ?? false) ? start + 1 : start
    }
    if let after = rest.first, own[after].block.isElsewhere(files), own[index].block.type == .databaseView {
      guard start < limit, told[start].block.attributes.page == own[index].block.attributes.page || (start + 1 < limit && told[start + 1].block.type == .table) else {
        return start
      }
      var end = start + 1
      if end < limit, told[end].block.type == .table { end += 1 }
      // How many rows there are.
      if end < limit, told[end].block.type == .paragraph, told[end].block.text.plain.contains(where: \.isNumber) { end += 1 }
      return end
    }
    let next = rest.first { !own[$0].block.isElsewhere(files) }
    return next.flatMap { next in (start..<limit).first { isSame(own[next], told[$0]) } } ?? limit
  }

  /// Whether a file has nothing for the block, such as a picture that was not chosen yet.
  private func isSilent(_ branch: BlockBranch) -> Bool {
    let attributes = branch.block.attributes
    return switch branch.block.type.known {
    case .image, .file: attributes.caption.isBlank && (attributes.file.map { !files.contains($0.blob) && $0.name.allSatisfy(\.isWhitespace) } ?? true)
    case .bookmark: (attributes.url ?? "").isEmpty && (attributes.linkTitle ?? "").isEmpty
    case .pageLink, .databaseView: attributes.page == nil
    case .table: attributes.tableColumns.isEmpty
    case nil: branch.block.text.isBlank && branch.children.isEmpty
    default: false
    }
  }

  private func isSame(_ own: BlockBranch, _ told: BlockBranch) -> Bool {
    let (left, right) = (own.block, told.block)
    guard left.type == right.type, Self.columns(of: left) == Self.columns(of: right), Self.file(of: left) == Self.file(of: right),
      TextMerge.isSame(left.text, right.text, isKnown: isPage)
    else { return false }
    switch left.type.known {
    case .pageLink: return left.attributes.page == right.attributes.page
    case .tableRow:
      let cells = (left.attributes.cells, right.attributes.cells)
      return Set(cells.0.keys).union(cells.1.keys).allSatisfy { TextMerge.isSame(cells.0[$0] ?? .empty, cells.1[$0] ?? .empty, isKnown: isPage) }
    default: return true
    }
  }

  // A block that was a picture or a table before may still know what was in it.

  private static func file(of block: Block) -> BlobID? { block.type.known.map(attached.contains) ?? false ? block.attributes.file?.blob : nil }

  private static func columns(of block: Block) -> Int { block.type == .table ? block.attributes.tableColumns.count : 0 }

  private func key(of branch: BlockBranch) -> Key? {
    guard let type = branch.block.type.known, !branch.block.isElsewhere(files), let words = words(of: branch.block.text) else { return nil }
    let attributes = branch.block.attributes
    var key = Key(type: type, words: words, file: Self.file(of: branch.block), page: type == .pageLink ? attributes.page : nil, columns: Self.columns(of: branch.block))
    if type == .tableRow {
      for (column, text) in attributes.cells.sorted(by: { $0.key < $1.key }) {
        guard let words = self.words(of: text) else { return nil }
        key.words += "\u{1}\(column)\u{2}" + words
      }
    }
    return key
  }

  private func words(of text: RichText) -> String? {
    var words = ""
    for span in text.withoutOuterSpaces.spans {
      switch span.style.target {
      case .date: return nil
      case .page(let page), .block(let page, _):
        guard isPage(page) else { return nil }
        words += "\u{1}\(page)\u{2}"
      case .url, nil: words += span.text
      }
    }
    return words
  }
}

/// Which block of a file is which one it had before the owner changed it.
enum BlockEdits {
  struct Pair {
    let told: Int
    let isSame: Bool
  }

  private static let mostChanges = 4_096
  /// How many blocks before and after are compared with one another, one with each.
  private static let compared = 10_000
  /// How alike two blocks have to be to be one that was edited.
  private static let least = 0.3

  /// For each block of `now` the one it was in `told`; nil for a new one.
  static func pairs(_ told: [BlockBranch], _ now: [BlockBranch]) -> [Pair?] {
    var numbers = [BlockBranch: Int]()
    func number(_ branch: BlockBranch) -> Int {
      let branch = branch.comparable()
      if let known = numbers[branch] { return known }
      numbers[branch] = numbers.count
      return numbers.count - 1
    }
    let keys = (told.map(number), now.map(number))
    var pairs = [Pair?](repeating: nil, count: now.count)
    for run in EditScript.runs(keys.0, keys.1, limit: mostChanges) ?? [EditScript.Run(old: told.indices, new: now.indices, isSame: false)] {
      if run.isSame {
        for (old, new) in zip(run.old, run.new) { pairs[new] = Pair(told: old, isSame: true) }
      } else {
        for (old, new) in edited(run.old, run.new, told, now) { pairs[new] = Pair(told: old, isSame: keys.0[old] == keys.1[new]) }
      }
    }
    return pairs
  }

  /// The most alike of both sides, in their order.
  private static func edited(_ old: Range<Int>, _ new: Range<Int>, _ told: [BlockBranch], _ now: [BlockBranch]) -> [(Int, Int)] {
    guard !old.isEmpty, !new.isEmpty else { return [] }
    if old.count == 1, new.count == 1, told[old.lowerBound].block.type == now[new.lowerBound].block.type { return [(old.lowerBound, new.lowerBound)] }
    guard old.count * new.count <= compared else {
      return zip(old, new).filter { told[$0].block.type == now[$1].block.type }.map { ($0, $1) }
    }
    let width = new.count + 1
    var scores = [Double](repeating: 0, count: (old.count + 1) * width)
    var alike = [Double](repeating: 0, count: old.count * new.count)
    let words = (told[old].map(words), now[new].map(words))
    for i in (0..<old.count).reversed() {
      for j in (0..<new.count).reversed() {
        let value = likeness(told[old.lowerBound + i], now[new.lowerBound + j], (words.0[i], words.1[j]))
        alike[i * new.count + j] = value
        let paired = value >= least ? value + scores[(i + 1) * width + j + 1] : 0
        scores[i * width + j] = max(paired, scores[(i + 1) * width + j], scores[i * width + j + 1])
      }
    }
    var result = [(Int, Int)]()
    var (i, j) = (0, 0)
    while i < old.count, j < new.count {
      let value = alike[i * new.count + j]
      if value >= least, scores[i * width + j] == value + scores[(i + 1) * width + j + 1] {
        result.append((old.lowerBound + i, new.lowerBound + j))
        (i, j) = (i + 1, j + 1)
      } else if scores[i * width + j] == scores[(i + 1) * width + j] {
        i += 1
      } else {
        j += 1
      }
    }
    return result
  }

  /// From 0 to 1.
  private static func likeness(_ left: BlockBranch, _ right: BlockBranch, _ words: ([Substring: Int], [Substring: Int])) -> Double {
    let isOneType = left.block.type == right.block.type
    if words.0.isEmpty, words.1.isEmpty { return !isOneType ? 0 : left.block.attributes == right.block.attributes ? 1 : 0.5 }
    let shared = words.0.reduce(0) { $0 + min($1.value, words.1[$1.key] ?? 0) }
    let share = Double(shared * 2) / Double(words.0.values.reduce(0, +) + words.1.values.reduce(0, +))
    return isOneType ? share : share * 0.8
  }

  /// The words of a block and of what is right inside it. Writing without spaces between its words is told apart by its letters.
  private static func words(of branch: BlockBranch) -> [Substring: Int] {
    var counts = [Substring: Int]()
    func add(_ text: RichText) {
      for word in text.plain.lowercased().split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }) {
        if word.utf8.count > 24 || word.unicodeScalars.contains(where: { $0.value > 0x2E80 }) {
          for index in word.indices { counts[word[index...index], default: 0] += 1 }
        } else {
          counts[word, default: 0] += 1
        }
      }
    }
    for text in branch.block.texts + branch.children.prefix(20).flatMap(\.block.texts) { add(text) }
    return counts
  }
}
