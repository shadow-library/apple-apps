import FolioCore
import Foundation
import ShadowDesignSystem

#if canImport(UIKit)
  import UIKit
#endif

/// What can be done with the blocks a menu was opened on. Everything a drag does is here as well.
@MainActor
struct BlockMenu {
  let context: BlockContext
  let id: BlockID

  private var model: PageEditorModel { context.model }
  private var surface: BlockSurface { context.surface }
  private var tree: BlockTree { context.tree }
  private var ids: [BlockID] { context.targets(at: id) }

  #if canImport(UIKit)
    var uiMenu: UIMenu { sections.uiMenu }
  #endif

  var sections: [BlockMenuSection] {
    guard let block = tree[id] else { return [] }
    guard context.isEditable else { return [BlockMenuSection(id: "own", items: own(block).filter(\.isForReading)), BlockMenuSection(id: "copy", items: [copy, copyLink])] }
    let own = ids.count == 1 ? own(block) : []
    return [
      BlockMenuSection(id: "own", items: own), BlockMenuSection(id: "form", items: form),
      BlockMenuSection(id: "copy", items: [duplicate, copy, cut] + (ids.count == 1 ? [copyLink] : [])),
      BlockMenuSection(id: "place", items: placeItems), BlockMenuSection(id: "more", items: more), BlockMenuSection(id: "delete", items: [delete]),
    ]
  }

  /// For every kind of block, on the selection.
  private func item(_ key: String, _ title: String, _ systemImage: String, isEnabled: Bool = true, _ run: @escaping () -> Void) -> BlockMenuItem {
    BlockMenuItem(key, title, systemImage: systemImage, isEnabled: isEnabled, run: run)
  }

  private func edit(_ change: @escaping (inout EditorState) -> EditorSelection?) -> () -> Void {
    { [model, view = context.view] in
      model.activate(view)
      model.perform(change)
    }
  }

  private var form: [BlockMenuItem] {
    let ids = ids
    let texts = ids.filter { tree[$0]?.type.known?.hasText ?? false }
    guard !texts.isEmpty else { return [] }
    let turns = SlashCommand.all.filter { $0.group == .turnInto }.compactMap { command -> BlockMenuItem? in
      guard case .turnInto(let type, let isToggleable) = command.action else { return nil }
      let isOn = texts.allSatisfy { tree[$0]?.type == .known(type) && (tree[$0]?.attributes.isToggleable ?? false) == isToggleable }
      return BlockMenuItem(command.id, BlockNames.title(of: command), isOn: isOn, run: edit { $0.turnInto(type, toggleable: isToggleable, texts) })
    }
    let shared = Set(texts.map { tree[$0]?.attributes.color })
    let isNewer = texts.contains { tree[$0]?.attributes.hasUnknownColor == true }
    let colors = ([nil] + FolioColor.allCases.map(Optional.some)).map { color in
      let name = color.map { String(localized: FolioPalette.name($0)) } ?? String(localized: "No Color", table: "Blocks")
      return BlockMenuItem("color-\(color?.rawValue ?? "none")", name, isOn: !isNewer && shared == [color], run: edit { $0.setColor(color, of: texts) })
    }
    return [
      BlockMenuItem("turn-into", String(localized: "Turn Into", table: "Blocks"), systemImage: "arrow.triangle.swap", menu: [BlockMenuSection(id: "kinds", items: turns)]),
      BlockMenuItem("color", String(localized: "Color", table: "Blocks"), systemImage: "paintpalette", menu: [Self.newer(isNewer), BlockMenuSection(id: "colors", items: colors)]),
    ]
  }

  /// Names the present choice where it is one that only a newer version has.
  private static func newer(_ isNewer: Bool) -> BlockMenuSection {
    BlockMenuSection(id: "newer", items: isNewer ? [BlockMenuItem("newer", String(localized: NewerVersion.name), isOn: true, isEnabled: false) {}] : [])
  }

  private var duplicate: BlockMenuItem {
    let ids = ids
    return item("duplicate", String(localized: "Duplicate", table: "Blocks"), "plus.square.on.square", edit { $0.duplicate(ids) })
  }

  private var copy: BlockMenuItem {
    let ids = ids
    return item("copy", String(localized: "Copy", table: "Blocks"), "doc.on.doc") { [surface, model] in surface.copy(ids, of: model) }
  }

  private var cut: BlockMenuItem {
    let ids = ids
    return item("cut", String(localized: "Cut", table: "Blocks"), "scissors") { [surface, model] in surface.cut(ids, of: model) }
  }

  private var copyLink: BlockMenuItem { item("copy-link", String(localized: "Copy Link", table: "Blocks"), "link") { [surface, model, id] in surface.copyLink(to: id, of: model) } }

  private var placeItems: [BlockMenuItem] {
    let ids = ids
    return [
      item("move-up", String(localized: "Move Up", table: "Blocks"), "arrow.up", edit { $0.moveUp(ids) }),
      item("move-down", String(localized: "Move Down", table: "Blocks"), "arrow.down", edit { $0.moveDown(ids) }),
      item("indent", String(localized: "Indent", table: "Blocks"), "increase.indent", edit { $0.indent(ids) }),
      item("outdent", String(localized: "Outdent", table: "Blocks"), "decrease.indent", edit { $0.outdent(ids) }),
      item("move-to-page", String(localized: "Move to Page…", table: "Blocks"), "arrow.turn.down.right") { [surface] in surface.sheet = .page(.move(ids)) },
    ]
  }

  private var more: [BlockMenuItem] {
    let ids = ids
    var items = [item("save", String(localized: "Save as Reusable Block…", table: "Blocks"), "square.on.square.dashed") { [surface] in surface.sheet = .save(ids) }]
    if ShadowDensity.current == .touch, !surface.isSelecting {
      items.append(
        item("select", String(localized: "Select Blocks", table: "Blocks"), "checkmark.circle") { [context, id] in
          context.choose(id)
          context.surface.isSelecting = true
        })
    }
    if let column = tree.ancestors(of: id).first(where: { tree[$0]?.type == .known(.column) }), let row = tree.parent(of: column) {
      items.append(
        BlockMenuItem(
          "column", String(localized: "Column", table: "Blocks"), systemImage: "rectangle.split.2x1", menu: ColumnMenu(context: context, row: row).sections(for: column)))
    }
    return items
  }

  private var delete: BlockMenuItem {
    let ids = ids
    return BlockMenuItem("delete", String(localized: "Delete", table: "Blocks"), systemImage: "trash", isDestructive: true, run: edit { $0.delete(ids) })
  }

  // Of one kind only

  private func own(_ block: Block) -> [BlockMenuItem] {
    let attributes = block.attributes
    return switch block.type.known {
    case .image: attributes.file.map { image($0, attributes) } ?? []
    case .file: attributes.file.map(file) ?? []
    case .bookmark: bookmark(attributes)
    case .pageLink: attributes.page.map(pageLink) ?? []
    case .databaseView: attributes.page.map { database($0, attributes.view) } ?? []
    case .code: code(block)
    case .callout: [item("icon", String(localized: "Change Icon…", table: "Blocks"), "face.smiling") { [surface, id] in surface.sheet = .icon(id) }]
    case .table: TableMenu(context: context, table: id).whole
    case .columns: ColumnMenu(context: context, row: id).whole
    case .synced: synced(attributes.template)
    case .conditional: [item("condition", String(localized: "Edit Condition…", table: "Blocks"), "arrow.triangle.branch") { [surface, id] in surface.sheet = .condition(id) }]
    default: []
    }
  }

  private func image(_ file: FileReference, _ attributes: BlockAttributes) -> [BlockMenuItem] {
    let id = id
    let widths = ImageMeasure.choices.map { choice in
      BlockMenuItem(
        "width-\(choice)", (Double(choice) / 1000).formatted(.percent.precision(.fractionLength(0))), isOn: attributes.widthPermille == choice,
        run: edit { $0.updateAttributes(of: [id]) { $0.widthPermille = choice } })
    }
    let natural = BlockMenuItem(
      "width-natural", String(localized: "Original Size", table: "Blocks"), isOn: attributes.widthPermille == nil,
      run: edit { $0.updateAttributes(of: [id]) { $0.widthPermille = nil } })
    let sides: [(BlockAlignment, String, String)] = [
      (.leading, String(localized: "Left", table: "Blocks"), "align.horizontal.left"), (.center, String(localized: "Center", table: "Blocks"), "align.horizontal.center"),
      (.trailing, String(localized: "Right", table: "Blocks"), "align.horizontal.right"),
    ]
    let aligned = sides.map { side in
      BlockMenuItem(
        "align-\(side.0.rawValue)", side.1, systemImage: side.2, isOn: !attributes.hasUnknownAlignment && attributes.alignment == side.0,
        run: edit { $0.updateAttributes(of: [id]) { $0.alignment = side.0 } })
    }
    return [
      item("open", String(localized: "Open", table: "Blocks"), "arrow.up.left.and.arrow.down.right") { [surface] in surface.quickLook(file) },
      BlockMenuItem("width", String(localized: "Width", table: "Blocks"), systemImage: "arrow.left.and.right", menu: [BlockMenuSection(id: "widths", items: [natural] + widths)]),
      BlockMenuItem(
        "align", String(localized: "Align", table: "Blocks"), systemImage: "align.horizontal.center",
        menu: [Self.newer(attributes.hasUnknownAlignment), BlockMenuSection(id: "sides", items: aligned)]),
      caption, replace(.images),
      item("copy-image", String(localized: "Copy Image", table: "Blocks"), "photo.on.rectangle") { [surface] in surface.copyPicture(file) }, saveCopy(file),
    ]
  }

  private func file(_ file: FileReference) -> [BlockMenuItem] {
    [item("open", String(localized: "Open", table: "Blocks"), "eye") { [surface] in surface.quickLook(file) }, caption, replace(.files), saveCopy(file)]
  }

  private var caption: BlockMenuItem {
    item("caption", String(localized: "Edit Caption", table: "Blocks"), "captions.bubble") { [context, id] in
      let end = context.tree.text(at: .caption(id))?.length ?? 0
      context.model.select(.text(TextSelection(.caption(id), caret: end)), in: context.view)
    }
  }

  private func replace(_ choice: BlockSurface.FileChoice) -> BlockMenuItem {
    item("replace", String(localized: "Replace…", table: "Blocks"), "arrow.2.squarepath") { [surface, id] in surface.chooseFiles(choice, at: .replacing(id)) }
  }

  private func saveCopy(_ file: FileReference) -> BlockMenuItem {
    item("save-copy", String(localized: "Save a Copy…", table: "Blocks"), "square.and.arrow.down") { [surface] in surface.saveCopy(of: file) }
  }

  private func bookmark(_ attributes: BlockAttributes) -> [BlockMenuItem] {
    let address = attributes.url
    return [
      item("open", String(localized: "Open Link", table: "Blocks"), "arrow.up.forward.square", isEnabled: address != nil) { [surface] in surface.openAddress(address) },
      item("address", String(localized: "Edit Bookmark…", table: "Blocks"), "pencil") { [surface, id] in surface.sheet = .address(id) },
    ]
  }

  private func pageLink(_ page: PageID) -> [BlockMenuItem] {
    var items = [item("open", String(localized: "Open", table: "Blocks"), "arrow.up.right.square") { [surface] in surface.open(.page(page)) }]
    if let openWindow = surface.openWindow {
      items.append(item("open-window", String(localized: "Open in New Window", table: "Blocks"), "macwindow.badge.plus") { openWindow(.page(page)) })
    }
    return items
  }

  private func database(_ page: PageID, _ view: ViewID?) -> [BlockMenuItem] {
    let id = id
    let views = (surface.views[page] ?? []).map { choice in
      BlockMenuItem("view-\(RowKey.make(choice.id.uuid))", choice.name, isOn: choice.id == view, run: edit { $0.updateAttributes(of: [id]) { $0.view = choice.id } })
    }
    return [
      item("open", String(localized: "Open as Page", table: "Blocks"), "arrow.up.left.and.arrow.down.right") { [surface] in surface.open(.page(page)) },
      BlockMenuItem("view", String(localized: "View", table: "Blocks"), systemImage: "rectangle.on.rectangle", menu: [BlockMenuSection(id: "views", items: views)]),
    ]
  }

  private func code(_ block: Block) -> [BlockMenuItem] {
    let id = id
    let current = block.attributes.language?.lowercased() ?? ""
    let languages = CodeLanguages.all.map { language in
      BlockMenuItem("language-\(language.id)", language.name, isOn: current == language.id, run: edit { $0.updateAttributes(of: [id]) { $0.language = language.id } })
    }
    let plain = BlockMenuItem("language-plain", CodeLanguages.name(of: nil), isOn: current.isEmpty, run: edit { $0.updateAttributes(of: [id]) { $0.language = nil } })
    let wraps = block.attributes.wrapsLines
    return [
      BlockMenuItem(
        "language", String(localized: "Language", table: "Blocks"), systemImage: "curlybraces",
        menu: [BlockMenuSection(id: "plain", items: [plain]), BlockMenuSection(id: "all", items: languages)]),
      BlockMenuItem(
        "wrap", String(localized: "Wrap Lines", table: "Blocks"), systemImage: "text.append", isOn: wraps, run: edit { $0.updateAttributes(of: [id]) { $0.wrapsLines = !wraps } }),
      item("copy-code", String(localized: "Copy Code", table: "Blocks"), "doc.on.doc") { BlockPasteboard.put(code: block.text.plain) },
    ]
  }

  private func synced(_ template: TemplateID?) -> [BlockMenuItem] {
    guard case .shown(let source)? = surface.synced?.state(of: template) else { return [] }
    return [
      item("original", String(localized: "Edit Original", table: "Blocks"), "pencil") { [surface] in surface.open(.page(source.page)) },
      item("unlink", String(localized: "Unlink", table: "Blocks"), "rectangle.on.rectangle.slash") { [surface, model, id] in surface.unlink(id, of: model) },
    ]
  }
}

extension BlockMenuItem {
  /// What a page that is locked still offers.
  fileprivate var isForReading: Bool { ["open", "open-window", "copy-image", "save-copy", "copy-code", "original"].contains(id) }
}
