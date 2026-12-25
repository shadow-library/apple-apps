import FolioCore

/// What the menus show as on and allow for the selection of an open page. It is worked out after every keystroke, so nothing in it goes through the whole page.
nonisolated struct EditorCommandState: Equatable {
  private(set) var active: Set<EditorCommand> = []
  private(set) var possible: Set<EditorCommand> = []

  init() {}

  init(_ editor: EditorState) {
    let tree = editor.tree
    let ids = editor.selection.blockIDs.filter(tree.contains)
    possible = [.insertImage, .insertFile, .insertTable, .insertDivider, .insertPage, .insertDatabase, .insertTemplate]
    guard let first = ids.first, let last = ids.last else { return }
    readMarks(of: editor, ids)
    readTypes(of: ids.compactMap { tree[$0] })
    possible.insert(.duplicate)
    if ids.contains(where: tree.canIndent) { possible.insert(.indent) }
    if ids.contains(where: tree.canOutdent) { possible.insert(.outdent) }
    if tree.canMove(first, up: true) { possible.insert(.moveUp) }
    if tree.canMove(last, up: false) { possible.insert(.moveDown) }
  }

  private mutating func readMarks(of editor: EditorState, _ ids: [BlockID]) {
    let hasWords: Bool
    switch editor.selection {
    case .none: return
    case .text(let current):
      hasWords = editor.tree[current.place.block]?.type != .known(.code)
      if hasWords { possible.formUnion([.link, .insertDate]) }
      if editor.link != nil { active.insert(.link) }
    case .blocks: hasWords = ids.contains { id in editor.tree[id]?.type.known.map { $0.hasText && $0 != .code } ?? false }
    }
    guard hasWords else { return }
    possible.formUnion(Self.marks.map(\.command))
    possible.insert(.highlight)
    if editor.canClearFormatting { possible.insert(.clearFormatting) }
    let marks = editor.activeMarks
    active.formUnion(Self.marks.filter { marks.contains($0.mark) }.map(\.command))
    if editor.isHighlighted { active.insert(.highlight) }
  }

  private mutating func readTypes(of blocks: [Block]) {
    let lines = blocks.filter { $0.type.known?.hasText ?? false }
    if !lines.isEmpty { possible.formUnion(Self.types.values) }
    if let type = lines.first?.type.known, lines.allSatisfy({ $0.type == .known(type) }), let command = Self.types[type] { active.insert(command) }
    let todos = lines.filter { $0.type == .known(.todo) }
    guard !todos.isEmpty else { return }
    possible.insert(.toggleCheck)
    if todos.allSatisfy(\.isChecked) { active.insert(.toggleCheck) }
  }

  private static let marks: [(command: EditorCommand, mark: TextMarks)] = [
    (.bold, .bold), (.italic, .italic), (.underline, .underline), (.strikethrough, .strikethrough), (.code, .code),
  ]

  private static let types: [BlockType: EditorCommand] = [
    .paragraph: .text, .heading1: .heading1, .heading2: .heading2, .heading3: .heading3, .bulleted: .bulletedList, .numbered: .numberedList, .todo: .todo,
    .toggle: .toggle, .quote: .quote, .callout: .callout, .code: .codeBlock,
  ]
}

extension EditorState {
  nonisolated var isHighlighted: Bool {
    guard case .text(let current) = selection, let text = tree.text(at: current.place) else { return false }
    guard !current.isCaret else { return typingStyle.highlight != nil }
    let spans = text.slice(current.range).spans
    return !spans.isEmpty && spans.allSatisfy { $0.style.highlight != nil }
  }
}

extension BlockTree {
  fileprivate nonisolated func canIndent(_ id: BlockID) -> Bool {
    guard let type = self[id]?.type.known, type.requiredParent == nil, let position = position(of: id), position.index > 0 else { return false }
    return self[children(of: position.parent)[position.index - 1]]?.type.known?.acceptsChildren ?? false
  }

  fileprivate nonisolated func canOutdent(_ id: BlockID) -> Bool {
    guard self[id]?.type.known?.requiredParent == nil, let parent = parent(of: id) else { return false }
    return self[parent]?.type.known?.hasText ?? true
  }

  fileprivate nonisolated func canMove(_ id: BlockID, up: Bool) -> Bool {
    guard let position = position(of: id) else { return false }
    let isAtEnd = up ? position.index == 0 : position.index == children(of: position.parent).count - 1
    guard isAtEnd else { return true }
    guard let parent = position.parent, let type = self[parent]?.type.known else { return false }
    return type != .columns && type != .table
  }
}
