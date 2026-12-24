import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What the menus, the handles and the keys do beyond the editor itself.
extension BlockSurface {
  /// Follows a link in this window. Other kinds of address than these are not opened.
  func open(_ target: InlineTarget) {
    switch target {
    case .url(let address): openAddress(address)
    case .page(let page): window?.navigator.push(.page(page))
    case .block(let page, let block): window?.navigator.push(.page(page), focus: block)
    case .date: break
    }
  }

  func openAddress(_ address: String?) {
    guard let address, let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return }
    openURL?(url)
  }

  func openInNewWindow(_ page: PageID) { openWindow?(id: FolioApp.pageWindow, value: FolioPlace.page(page)) }

  /// Return or a double click on a block without text.
  func open(_ id: BlockID, in model: PageEditorModel, view: UUID) {
    guard let block = model.editor.tree[id] else { return }
    switch block.type.known {
    case .image, .file: if let file = block.attributes.file { quickLook(file) }
    case .bookmark: block.attributes.url == nil ? sheet = .address(id) : openAddress(block.attributes.url)
    case .pageLink, .databaseView: if let page = block.attributes.page { window?.navigator.push(.page(page)) }
    case .synced: if case .shown(let source)? = synced?.state(of: block.attributes.template) { window?.navigator.push(.page(source.page)) }
    default:
      model.activate(view)
      model.perform { $0.addLine(after: id) }
    }
  }

  // Files

  func quickLook(_ file: FileReference) {
    window?.perform(Self.fileFailure) { [weak self] in self?.preview = try await self?.services?.attachments.namedCopy(of: file) }
  }

  func saveCopy(of file: FileReference) {
    window?.perform(Self.fileFailure) { [weak self] in
      guard let url = try await self?.services?.attachments.namedCopy(of: file) else { return }
      self?.export = ExportedFile(url: url)
    }
  }

  func copyPicture(_ file: FileReference) {
    window?.perform(Self.fileFailure) { [weak self] in
      guard let services = self?.services else { return }
      try await BlockPasteboard.put(picture: services.attachments.url(of: file), type: file.type)
      self?.window?.say(LocalizedStringResource("Image copied", table: "Blocks"), systemImage: "doc.on.doc")
    }
  }

  func chooseFiles(_ choice: FileChoice, at place: AttachmentPlace) {
    attachmentPlace = place
    #if os(iOS)
      if choice == .images {
        isChoosingPhotos = true
        return
      }
    #endif
    fileChoice = choice
  }

  static let fileFailure: FolioErrors.Headline = { _ in String(localized: "The file could not be opened.", table: "Blocks") }

  // The clipboard

  func copy(_ ids: [BlockID], of model: PageEditorModel) {
    let branches = model.editor.copy(ids)
    if !branches.isEmpty { BlockPasteboard.put(branches, titles: titles(in: branches)) }
  }

  func cut(_ ids: [BlockID], of model: PageEditorModel) {
    guard model.isEditable else { return }
    copy(ids, of: model)
    model.perform { $0.delete(ids) }
  }

  /// A link to a block, which another page shows as a mention that opens at this place.
  func copyLink(to id: BlockID, of model: PageEditorModel) {
    let words = model.editor.tree.text(at: .text(id))?.plain.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let name = words.isEmpty ? BlockNames.title(of: model.editor.tree[id]) : String(words.prefix(80))
    var style = InlineStyle()
    style.target = .block(model.page, id)
    BlockPasteboard.put(RichText(name, style))
    window?.say(LocalizedStringResource("Link copied. Paste it into any page.", table: "Blocks"), systemImage: "link")
  }

  func paste(into model: PageEditorModel, view: UUID) {
    guard model.isEditable else { return }
    let items = BlockPasteboard.items()
    if let content = items.attachment { return model.paste(content) }
    window?.perform { [weak model] in
      guard let read = try await BlockPasteboard.read(items.words) else { return }
      model?.activate(view)
      model?.paste(.blocks(read.branches))
    }
  }

  // Blocks and pages

  /// Moves blocks to the end of another page. They are saved there before they leave this one, so a failure can only leave them in both.
  func move(_ ids: [BlockID], of model: PageEditorModel, to page: PageID, titled title: String) {
    guard let services, page != model.page else { return }
    let branches = model.editor.copy(ids)
    guard !branches.isEmpty else { return }
    window?.perform { [weak self] in
      try await BlockMoves.append(branches, to: page, editors: services.editors, workspace: services.workspace)
      model.perform { $0.delete(ids) }
      let message = LocalizedStringResource("Moved to “\(title)”", table: "Blocks")
      let button = ShadowToastButton(LocalizedStringResource("Open", table: "Blocks"), identifier: BlocksAccessibilityID.menu("moved-open")) { [weak self] in
        self?.window?.navigator.push(.page(page))
      }
      self?.window?.say(message, systemImage: "arrow.turn.down.right", action: button)
    }
  }

  func unlink(_ id: BlockID, of model: PageEditorModel) {
    guard let services else { return }
    window?.perform({ _ in String(localized: "The block could not be unlinked.", table: "Blocks") }) {
      await model.flush()
      _ = try await SyncedBlocks(services.workspace).unlink(id, on: model.page)
    }
  }

  func title(of page: PageID) -> String {
    let title = references?[page]?.page?.title ?? ""
    return title.isEmpty ? String(localized: "Untitled", table: "Blocks") : title
  }

  func titles(in branches: [BlockBranch]) -> [PageID: String] {
    var titles = [PageID: String]()
    var queue = branches
    while let next = queue.popLast() {
      if let page = next.block.attributes.page { titles[page] = title(of: page) }
      queue.append(contentsOf: next.children)
    }
    return titles
  }
}

/// Puts blocks at the end of a page that is not the one on screen.
@MainActor
enum BlockMoves {
  static func append(_ branches: [BlockBranch], to page: PageID, editors: PageEditors, workspace: FolioWorkspace) async throws {
    let saver = EditorSaver(workspace)
    // A page open in another window has words that are not stored yet, which its own editor merges with what is written here.
    await editors.flush(page)
    var editor = try await saver.open(page)
    let end = BlockPosition(index: editor.tree.roots.count)
    guard editor.insert(branches, at: end) != nil, let commit = editor.beginCommit() else { throw FolioError(.absent, "Nothing to move") }
    _ = try await saver.save(commit)
  }
}
