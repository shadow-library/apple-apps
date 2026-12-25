import FolioCore
import Foundation
import Observation
import ShadowAppShell
import SwiftUI

/// What one view of a page needs around its blocks: what is asked, dragged and selected, and what the blocks point to. The blocks find it in the environment.
@MainActor
@Observable
final class BlockSurface {
  /// On touch, taps choose blocks and a bar below acts on them.
  var isSelecting = false
  private(set) var drop: DropIndicator?
  var sheet: BlockSheet?
  var isChoosingPhotos = false
  var fileChoice: FileChoice?
  /// Shown by Quick Look, as a copy under the file's own name.
  var preview: URL?
  var export: ExportedFile?
  private(set) var linked: Set<PageID> = []
  private(set) var showsSynced = false
  private(set) var references: PageReferences?
  private(set) var views: [PageID: [ViewChoice]] = [:]
  private(set) var synced: SyncedContent?
  /// The template the page is the content of, which is where conditions belong.
  private(set) var template: TemplateRecord?

  /// Where new pictures and files go, set when the owner is asked for them.
  @ObservationIgnored var attachmentPlace = AttachmentPlace.after(nil)
  @ObservationIgnored var cursor: BlockCursor?
  /// The lines on screen, which is how far Page Up and Page Down go.
  @ObservationIgnored var shown: Set<BlockID> = []
  @ObservationIgnored var window: FolioWindowModel?
  @ObservationIgnored private(set) var services: FolioServices?
  @ObservationIgnored private(set) var openURL: OpenURLAction?
  /// Opens a place in a window of its own. Nil where there is only ever one window, as on an iPhone.
  @ObservationIgnored var openWindow: ((FolioPlace) -> Void)?

  enum FileChoice: Identifiable, Hashable {
    case images, files
    var id: Self { self }
  }

  nonisolated struct ViewChoice: Hashable, Identifiable {
    let id: ViewID
    let name: String
  }

  struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
  }

  func connect(services: FolioServices, window: FolioWindowModel, openURL: OpenURLAction, openWindow: OpenWindowAction, opensWindows: Bool) {
    self.services = services
    self.window = window
    self.openURL = openURL
    self.openWindow = opensWindows ? { place in openWindow(id: FolioApp.pageWindow, value: place) } : nil
  }

  func show(drop new: DropIndicator?) { if new != drop { drop = new } }

  func endDrop(over line: BlockID) { if drop?.line == line { drop = nil } }

  /// The pages the blocks point to, whose titles and icons are followed.
  func collectLinks(of tree: BlockTree) {
    var pages = Set<PageID>()
    var hasSynced = false
    for id in tree.ordered {
      guard let block = tree[id] else { continue }
      switch block.type.known {
      case .pageLink, .databaseView: if let page = block.attributes.page { pages.insert(page) }
      case .synced: hasSynced = true
      default: break
      }
    }
    if pages != linked { linked = pages }
    if hasSynced != showsSynced { showsSynced = hasSynced }
  }

  // Each of these follows the workspace for as long as the calling task runs. What was read last stays on screen when reading stops.

  func followLinks(in workspace: FolioWorkspace) async {
    let pages = Array(linked)
    guard !pages.isEmpty else { return }
    let changes = workspace.observe(PageReferences.kinds.union([.view])) { reads in
      let references = try PageReferences.load(pages, in: reads)
      var views = [PageID: [ViewChoice]]()
      for reference in references.all where reference.page?.variant == .known(.database) {
        views[reference.id] = try reads.views(of: reference.id).map { ViewChoice(id: $0.id, name: $0.name) }
      }
      return LinkedPages(references: references, views: views)
    }
    do {
      for try await found in changes {
        if references != found.references { references = found.references }
        if views != found.views { views = found.views }
      }
    } catch {}
  }

  func followSynced(on page: PageID, in workspace: FolioWorkspace) async {
    do {
      for try await found in workspace.observe([.block, .template], { try SyncedContent.load(on: page, in: $0) }) where synced != found { synced = found }
    } catch {}
  }

  func followTemplate(of page: PageID, in workspace: FolioWorkspace) async {
    let changes = workspace.observe([.page, .template]) { reads -> TemplateRecord? in
      guard case .template(let id) = try reads.page(page)?.place.container else { return nil }
      return try reads.template(id)
    }
    do {
      for try await found in changes where template != found { template = found }
    } catch {}
  }

  private nonisolated struct LinkedPages: Equatable, Sendable {
    let references: PageReferences
    let views: [PageID: [ViewChoice]]
  }
}

/// What the views of one page's blocks share.
struct BlockContext {
  let model: PageEditorModel
  let surface: BlockSurface
  let view: UUID
  let layout: PageLayout
  let isCompact: Bool

  var isEditable: Bool { model.isEditable }
  var tree: BlockTree { model.editor.tree }

  /// A change made in this view without its caret, such as a box that is ticked. The page can be open in another window too, whose step it would be otherwise.
  func perform(caret rule: CaretRule = .follows, _ command: (inout EditorState) -> EditorSelection?) { activated().perform(caret: rule, command) }

  /// For what goes in at the caret of this view after something else was on screen, such as a sheet: the caret can be in another window by then.
  func activated() -> PageEditorModel {
    model.activate(view)
    return model
  }

  /// How the words at a place are set. Everything that depends on the page is decided here.
  func style(of block: Block, at place: TextPlace, isHeader: Bool = false, hasCaret: Bool = false) -> BlockTextStyle {
    var style = BlockTextStyle(font: layout.font, isSmall: layout.usesSmallText)
    switch place {
    case .cell: style.role = isHeader ? .headerCell : .cell
    case .caption:
      style.role = .caption
      style.placeholder = String(localized: "Caption", table: "Blocks")
    case .text:
      style.role = Self.role(of: block)
      style.color = block.type == .callout ? nil : block.attributes.color
      style.isDone = block.type == .todo && block.isChecked
      style.placeholder = isEditable ? BlockNames.placeholder(for: block, hasCaret: hasCaret) : nil
    }
    return style
  }

  static func role(of block: Block) -> BlockTextStyle.Role {
    switch block.type.known {
    case .heading1: .heading(1)
    case .heading2: .heading(2)
    case .heading3: .heading(3)
    case .quote: .quote
    case .code: .code
    default: .body
    }
  }

  /// Follows a link. A place on this page is gone to right here, since the page can be part of another screen, such as a template's.
  func open(_ target: InlineTarget) {
    if case .block(model.page, let block) = target { surface.window?.navigator.point(to: block, on: model.page) } else { surface.open(target) }
  }

  func handle(_ event: BlockTextEvent, at place: TextPlace) {
    switch event {
    case .open(let target): open(target)
    case .paste(.blocks(let branches), _) where takesDrag(branches, at: place): break
    default: model.handle(event, at: place, in: view)
    }
  }

  /// A text view that takes a drop itself does not know a move from a copy, so blocks that come from the drag under way are moved here.
  private func takesDrag(_ branches: [BlockBranch], at place: TextPlace) -> Bool {
    guard let drag = BlockDrags.shared.current, drag.model.editor.copy(drag.ids).map(\.block.type) == branches.map(\.block.type) else { return false }
    BlockDrags.shared.end(drag.id)
    return model.accept(drag, copying: false, at: DropTarget(model.editor.tree.freeLine(of: place.block), .after), in: view)
  }
}

extension BlockTree {
  /// The block a line is dropped beside: the table for one of its rows.
  nonisolated func freeLine(of id: BlockID) -> BlockID { self[id]?.type == .known(.tableRow) ? parent(of: id) ?? id : id }
}
