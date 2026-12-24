import FolioCore
import Foundation
import Observation

/// Something to keep as a file of the workspace, wherever it comes from.
nonisolated enum IncomingFile: Sendable {
  case file(URL)
  /// Written for this purpose, and deleted once it is kept.
  case temporary(URL)
  case data(Data, type: String, name: String?)
  /// Still on its way, as from the photo library or another app.
  case promised(@Sendable () async throws -> IncomingFile)
}

/// A source once it is read: what the workspace needs to know to keep it.
nonisolated struct AttachmentDraft: Sendable {
  enum Content: Sendable {
    case file(URL)
    case data(Data)
  }

  let content: Content
  let name: String
  let type: String
  /// Set for a picture that can be shown.
  let size: ImageSize?

  struct ImageSize: Hashable, Sendable {
    let width: Int
    let height: Int
  }
}

nonisolated enum AttachmentRefusal: Error, Hashable {
  case tooLarge(name: String)
  case folder(name: String)
  case unreadable(name: String)
  case notAPicture(name: String)
}

/// Where the blocks of new files go.
nonisolated enum AttachmentPlace: Hashable {
  /// After a block, or in its place when it is an empty line; at the end of the page without one.
  case after(BlockID?)
  case drop(DropTarget)
  /// The block takes the file in place of the one it shows.
  case replacing(BlockID)
}

/// Takes files into a page: they are read and kept away from the main actor, one after the other so that a folder full of photos does not fill the memory, and their
/// blocks come into the page together. It goes on while the page's window shows something else.
@MainActor
@Observable
final class AttachmentIntake {
  typealias Reader = @Sendable (IncomingFile, _ keep: @Sendable (AttachmentDraft) async throws -> FileReference) async throws -> FileReference

  struct Progress: Equatable {
    var done: Int
    var total: Int
  }

  private(set) var progress: Progress?
  /// What could not be added, for the page's window to say; it clears it.
  var problems: [AttachmentProblem] = []
  @ObservationIgnored private let read: Reader
  /// One for each time files were chosen, waiting for the one before.
  @ObservationIgnored private var running: [Task<Void, Never>] = []

  init(read: @escaping Reader) {
    self.read = read
  }

  func take(_ sources: [IncomingFile], into model: PageEditorModel, at place: AttachmentPlace) {
    guard !sources.isEmpty, model.isEditable, model.phase == .ready else { return }
    progress = Progress(done: progress?.done ?? 0, total: (progress?.total ?? 0) + sources.count)
    let (before, selection) = (running.last, model.editor.selection)
    // The model is held on purpose: files chosen for a page belong into it even when the owner has moved on.
    running.append(
      Task { [read] in
        await before?.value
        await keep(sources, in: model, at: place, chosenAt: selection, read)
        finish()
      })
  }

  /// What is kept already stays out of the page as well.
  func stop() {
    for task in running { task.cancel() }
  }

  private func keep(_ sources: [IncomingFile], in model: PageEditorModel, at place: AttachmentPlace, chosenAt selection: EditorSelection, _ read: Reader) async {
    let workspace = model.workspace
    let isPictureNeeded = if case .replacing(let id) = place { model.editor.tree[id]?.type == .known(.image) } else { false }
    var kept = [FileReference]()
    for source in sources {
      guard !Task.isCancelled else { return }
      do {
        kept.append(
          try await read(source) { draft in
            if isPictureNeeded, draft.size == nil { throw AttachmentRefusal.notAPicture(name: draft.name) }
            let size = draft.size.map { ($0.width, $0.height) }
            return switch draft.content {
            case .file(let url): try await workspace.addFile(contentsOf: url, name: draft.name, type: draft.type, size: size)
            case .data(let data): try await workspace.addFile(data, name: draft.name, type: draft.type, size: size)
            }
          })
      } catch let refusal as AttachmentRefusal {
        problems.append(.refused(refusal))
      } catch is CancellationError {
        return
      } catch {
        problems.append(.failed(FolioErrors.presented(error)))
      }
      progress?.done += 1
    }
    guard !Task.isCancelled else { return }
    model.place(kept, at: place, chosenAt: selection)
    // Nobody may be looking at the page any more, and until it is stored nothing names the files.
    if !kept.isEmpty { await model.flush() }
  }

  private func finish() {
    running.removeFirst()
    if running.isEmpty { progress = nil }
  }
}

extension PageEditorModel {
  /// The blocks of files the workspace keeps. A page that was closed or locked meanwhile takes none, and the workspace lets go of what no block names. The caret goes
  /// after them only when the owner waited for them where they were chosen: reading a file takes a while, and typing goes on.
  func place(_ files: [FileReference], at place: AttachmentPlace, chosenAt selection: EditorSelection) {
    guard let first = files.first else { return }
    // An empty line makes way for the blocks. The page does not know yet that words are being composed in this one.
    if isComposing, case .after(let id?) = place, editor.tree[id]?.text.isEmpty == true { Compositions.shared.endAll() }
    let caret: CaretRule = isWaiting(at: selection) ? .follows : .stays
    let blocks = files.map(Self.block(showing:))
    let branches = blocks.map { BlockBranch($0) }
    switch place {
    case .replacing(let id):
      perform(caret: .stays) { editor in editor.updateAttributes(of: [id]) { $0.file = first } }
    case .drop(let target) where editor.tree.contains(target.block):
      if !perform(caret: caret, { $0.drop(branches, on: target) }) { append(branches, caret) }
    case .after(let id?) where editor.tree.contains(id): perform(caret: caret) { $0.put(branches, after: id) }
    case .drop, .after: append(branches, caret)
    }
  }

  private func isWaiting(at selection: EditorSelection) -> Bool {
    guard editor.selection == selection, !isComposing else { return false }
    return switch selection {
    case .none: false
    case .text: isWriting
    case .blocks: true
    }
  }

  private func append(_ branches: [BlockBranch], _ caret: CaretRule) {
    let end = BlockPosition(index: editor.tree.roots.count)
    perform(caret: caret) { $0.insert(branches, at: end) }
  }

  static func block(showing file: FileReference) -> Block {
    var block = Block(file.width == nil ? .file : .image)
    block.attributes.file = file
    return block
  }
}

extension EditorState {
  /// Puts blocks after one, or in its place when it is an empty line; at the end without one.
  mutating func put(_ branches: [BlockBranch], after id: BlockID?) -> EditorSelection? {
    guard let id else { return insert(branches, at: BlockPosition(index: tree.roots.count)) }
    // Worked out on a copy, so that taking it back is one step.
    var copy = self
    var last = id
    for branch in branches {
      guard copy.insertBlock(branch, at: last) != nil else { return nil }
      // An empty line turned into a block keeps its own id.
      if copy.tree.contains(branch.block.id) { last = branch.block.id }
    }
    guard apply(copy.tree) != nil else { return nil }
    return select(copy.selection)
  }
}
