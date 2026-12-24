import Foundation
import ShadowSync

/// A page of the app's own export that was changed in its file. The file's words win, and everything the file has no place for stays as the record has it. Three sides
/// tell which is which: `own`, the page's blocks from the record; `told`, what its file said when it was written; and `now`, what the file says.
struct BlockMerge {
  /// What can be shown here: pages that are in the import or the workspace, and templates.
  let isPage: (PageID) -> Bool
  let isTemplate: (TemplateID) -> Bool
  /// Attachments that came with the import.
  let files: Set<BlobID>

  /// The block of the result that stands for each one of the file.
  private(set) var ids: [BlockID: BlockID] = [:]
  /// Blocks that are the record's, by their ids.
  private(set) var kept = Set<BlockID>()
  /// Databases whose rows were changed in a table that only shows them.
  private(set) var ignored: [PageID: Int] = [:]
  /// Blocks of the record that could not be found again in the file, or show something from elsewhere that was changed in the file.
  private(set) var lost = 0

  init(isPage: @escaping (PageID) -> Bool, isTemplate: @escaping (TemplateID) -> Bool, files: Set<BlobID> = []) {
    self.isPage = isPage
    self.isTemplate = isTemplate
    self.files = files
  }

  mutating func merged(_ own: [BlockBranch], told: [BlockBranch], now: [BlockBranch]) -> [BlockBranch] {
    if own.isEmpty { return now }
    let captions = Captions(of: own, isPage)
    let told = captions.folded(told)
    let now = captions.folded(now, as: told)
    let places = BlockAlignment(isPage: isPage, files: files).places(of: own, in: told)
    let pairs = BlockEdits.pairs(told, now)
    var owner = [Int?](repeating: nil, count: told.count)
    for (index, place) in places.enumerated() { for line in place ?? 0..<0 { owner[line] = index } }
    var line = [Int?](repeating: nil, count: told.count)
    for (index, pair) in pairs.enumerated() { if let pair { line[pair.told] = index } }

    var result = [BlockBranch]()
    var taken = Set<Int>()
    var next = 0
    /// Blocks that write nothing go after the one they came after.
    func addSilent(after index: Int) {
      for next in own.indices.suffix(from: index + 1) {
        guard places[next]?.isEmpty ?? false else { break }
        if isKnown(own[next]) { result.append(own[next]) }
      }
    }
    addSilent(after: -1)
    for (index, branch) in now.enumerated() where index >= next {
      guard let pair = pairs[index], let place = owner[pair.told], let run = places[place] else {
        result.append(branch)
        continue
      }
      let source = own[place]
      guard source.block.isElsewhere(files) else {
        result.append(restored(source, told[pair.told], branch, isSame: pair.isSame))
        addSilent(after: place)
        continue
      }
      if taken.contains(place) { continue }
      let isWhole = run.enumerated().allSatisfy { step, told in line[told] == index + step && pairs[index + step]?.isSame ?? false }
      if source.block.type == .conditional, !isWhole, isKnown(source), let last = run.compactMap({ line[$0] }).max() {
        let lines = index...max(index, last)
        if lines.allSatisfy({ pairs[$0].map { owner[$0.told] == place } ?? true }) {
          taken.insert(place)
          kept.insert(source.block.id)
          result.append(BlockBranch(source.block, merged(source.children, told: Array(told[run]), now: Array(now[lines]))))
          next = last + 1
          addSilent(after: place)
          continue
        }
      }
      guard isKnown(source), isWhole || source.block.type == .databaseView else {
        if isKnown(source), !isWhole, run.first(where: { line[$0] != nil }) == pair.told { lost += 1 }
        result.append(branch)
        continue
      }
      taken.insert(place)
      keep([source])
      result.append(source)
      let changes = run.count { told in line[told].flatMap { pairs[$0] }.map { !$0.isSame } ?? false }
      if changes > 0, let page = source.block.attributes.page { ignored[page, default: 0] += changes }
      addSilent(after: place)
    }
    lost += places.count { $0 == nil }
    return result
  }

  // One block.

  private mutating func restored(_ own: BlockBranch, _ told: BlockBranch, _ now: BlockBranch, isSame: Bool) -> BlockBranch {
    let id = own.block.id
    ids[told.block.id] = id
    ids[now.block.id] = id
    var (told, now) = (told, now)
    if own.block.type == .table, now.block.type == .table { TableColumns(own, told).apply(to: &told, &now) }
    let before = (ignored, lost)
    let children = merged(own.children, told: told.children, now: now.children)
    if isSame, isKnown(own) {
      (ignored, lost) = before
      keep([own])
      return own
    }
    kept.insert(id)
    var block = own.block
    if now.block.type != told.block.type { block.type = now.block.type }
    if now.block.isChecked != told.block.isChecked { block.isChecked = now.block.isChecked }
    block.text = merged(own.block.text, told.block.text, now.block.text)
    block.attributes = merged(own.block.attributes, told.block.attributes, now.block.attributes)
    if own.block.type == .table { block.attributes.tableColumns = now.block.attributes.tableColumns }
    return BlockBranch(block, children)
  }

  private func merged(_ own: RichText, _ told: RichText, _ now: RichText) -> RichText { TextMerge(own, told: told, isKnown: isPage)?.merged(now) ?? now }

  private func merged(_ own: BlockAttributes, _ told: BlockAttributes, _ now: BlockAttributes) -> BlockAttributes {
    var result = own
    for name in Set(told.members.keys).union(now.members.keys) where told.members[name] != now.members[name] { result.members[name] = now.members[name] }
    if !own.caption.isEmpty || !now.caption.isEmpty { result.caption = merged(own.caption, told.caption, now.caption) }
    let cells = (own.cells, told.cells, now.cells)
    if !cells.0.isEmpty || !cells.2.isEmpty {
      result.cells = Dictionary(
        uniqueKeysWithValues: Set(cells.0.keys).union(cells.2.keys).map { id in
          (id, merged(cells.0[id] ?? .empty, cells.1[id] ?? .empty, cells.2[id] ?? .empty))
        })
    }
    return result
  }

  private mutating func keep(_ branches: [BlockBranch]) {
    for branch in branches {
      kept.insert(branch.block.id)
      keep(branch.children)
    }
  }

  /// Whether everything a branch shows or names is there to be shown.
  func isKnown(_ branch: BlockBranch) -> Bool {
    let block = branch.block
    let isShown: Bool =
      switch block.type.known {
      case .synced: block.attributes.template.map(isTemplate) ?? true
      case .databaseView, .pageLink: block.attributes.page.map(isPage) ?? true
      default: true
      }
    return isShown && block.texts.allSatisfy { $0.targets.allSatisfy { $0.page.map(isPage) ?? true } } && branch.children.allSatisfy(isKnown)
  }
}

extension Block {
  /// Whether what stands for it in a file is written elsewhere, or is other blocks than itself: only words, where an attachment was not there.
  func isElsewhere(_ files: Set<BlobID>) -> Bool {
    switch type.known {
    case .synced, .databaseView, .conditional, nil: true
    case .image, .file: attributes.file.map { !files.contains($0.blob) } ?? false
    default: false
    }
  }
}

/// Words below a table, a piece of code or a web link stand in a paragraph of their own in a file.
private struct Captions {
  private static let types: [BlockType] = [.code, .table, .bookmark]

  private let texts: [RichText]
  private let isPage: (PageID) -> Bool

  init(of own: [BlockBranch], _ isPage: @escaping (PageID) -> Bool) {
    texts = own.filter { Self.isHolder($0) }.map(\.block.attributes.caption).filter { !$0.isEmpty }
    self.isPage = isPage
  }

  private static func isHolder(_ branch: BlockBranch) -> Bool { branch.block.type.known.map(types.contains) ?? false }

  func folded(_ branches: [BlockBranch]) -> [BlockBranch] { folded(branches) { words in texts.contains { TextMerge.isSame($0, words, isKnown: isPage) } } }

  /// Only those that are as they were: others may be anything the owner wrote there.
  func folded(_ branches: [BlockBranch], as told: [BlockBranch]) -> [BlockBranch] {
    let known = Set(told.map(\.block.attributes.caption))
    return folded(branches) { known.contains($0) }
  }

  private func folded(_ branches: [BlockBranch], where isCaption: (RichText) -> Bool) -> [BlockBranch] {
    guard !texts.isEmpty else { return branches }
    var result = [BlockBranch]()
    for branch in branches {
      if let last = result.last, Self.isHolder(last), last.block.attributes.caption.isEmpty, branch.block.type == .paragraph, branch.children.isEmpty,
        branch.block.attributes.isEmpty, !branch.block.text.isEmpty, isCaption(branch.block.text)
      {
        result[result.count - 1].block.attributes.caption = branch.block.text
      } else {
        result.append(branch)
      }
    }
    return result
  }
}

/// Gives the columns of a table that was read from a file the ids they have in the record.
private struct TableColumns {
  private let own: [TableColumn]

  init(_ own: BlockBranch, _ told: BlockBranch) {
    let columns = own.block.attributes.tableColumns
    self.own = columns.count == told.block.attributes.tableColumns.count ? columns : told.block.attributes.tableColumns
  }

  func apply(to told: inout BlockBranch, _ now: inout BlockBranch) {
    let (old, new) = (told.block.attributes.tableColumns.map(\.id), now.block.attributes.tableColumns.map(\.id))
    let names = Dictionary(zip(old, own)) { first, _ in first }
    var found = Dictionary(zip(new, own)) { first, _ in first }
    if old.count != new.count {
      found = [:]
      var numbers = [[String]: Int]()
      func heads(_ table: BlockBranch, _ ids: [String]) -> [String] { ids.map { table.children.first?.block.attributes.cells[$0]?.plain ?? "" } }
      // Columns go by their first cells, or where those do not tell them apart by all there is in them.
      let isNamed = [heads(told, old), heads(now, new)].allSatisfy { Set($0).count == $0.count && !$0.contains("") }
      func number(_ column: String, _ table: BlockBranch) -> Int {
        let words = table.children.prefix(isNamed ? 1 : .max).map { $0.block.attributes.cells[column]?.plain ?? "" }
        return numbers[words]
          ?? {
            numbers[words] = numbers.count
            return numbers.count - 1
          }()
      }
      let numbered = (old.map { number($0, told) }, new.map { number($0, now) })
      for run in EditScript.runs(numbered.0, numbered.1, limit: 200) ?? [] where run.isSame { for (left, right) in zip(run.old, run.new) { found[new[right]] = own[left] } }
    }
    Self.rename(&told, names)
    Self.rename(&now, found)
  }

  private static func rename(_ table: inout BlockBranch, _ names: [String: TableColumn]) {
    table.block.attributes.tableColumns = table.block.attributes.tableColumns.map { names[$0.id] ?? $0 }
    for index in table.children.indices where table.children[index].block.type == .tableRow {
      let cells = table.children[index].block.attributes.cells
      table.children[index].block.attributes.cells = Dictionary(cells.map { (names[$0]?.id ?? $0, $1) }) { first, _ in first }
    }
  }
}
