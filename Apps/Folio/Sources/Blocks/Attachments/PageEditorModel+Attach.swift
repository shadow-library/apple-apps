import FolioCore
import Foundation

extension PageEditorModel {
  /// The files on their way into this page; every window that shows the page tells of them.
  var intake: AttachmentIntake { AttachmentIntakes.shared.intake(of: self) }

  /// Keeps pictures and files in the workspace and puts their blocks at the caret.
  func attach(_ content: PastedContent) {
    let anchor = editor.selection.blockIDs.last
    switch content {
    case .image(let data, let type): intake.take([.data(data, type: type, name: nil)], into: self, at: .after(anchor))
    case .files(let urls): intake.take(urls.map { .file($0) }, into: self, at: .after(anchor))
    case .provided(let files): intake.take(files.sources, into: self, at: .after(anchor))
    case .blocks, .url, .plain: paste(content)
    }
  }
}

/// The intakes of the pages that are open. A page keeps its own for as long as its editor lives.
@MainActor
private final class AttachmentIntakes {
  static let shared = AttachmentIntakes()

  private struct Entry {
    weak var model: PageEditorModel?
    let intake: AttachmentIntake
  }

  private var entries: [ObjectIdentifier: Entry] = [:]

  func intake(of model: PageEditorModel) -> AttachmentIntake {
    let id = ObjectIdentifier(model)
    if let entry = entries[id], entry.model === model { return entry.intake }
    entries = entries.filter { $0.value.model != nil }
    let intake = AttachmentIntake { source, keep in try await AttachmentReader.read(source, keep) }
    entries[id] = Entry(model: model, intake: intake)
    return intake
  }
}
