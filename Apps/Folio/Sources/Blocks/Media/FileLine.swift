import FolioCore
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// A file kept in the page: what it is called, what it is, and whether this device holds it.
struct FileLine: View {
  let context: BlockContext
  let block: BlockModel
  @Binding var hasCaret: Bool

  private var id: BlockID { block.id }
  private var attributes: BlockAttributes { block.block.attributes }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      if let file = attributes.file {
        FileCard(context: context, id: id, file: file)
        if !attributes.caption.isEmpty || (context.isEditable && (hasCaret || block.isSelected || block.caret?.place == .caption(id))) {
          BlockWords(context: context, block: block, place: .caption(id), style: context.style(of: block.block, at: .caption(id)), label: Text("Caption", tableName: "Blocks")) {
            hasCaret = $0
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } else {
        MissingFile(title: Text("Add a file", tableName: "Blocks"), systemImage: "paperclip", id: id, isEditable: context.isEditable) {
          context.surface.chooseFiles(.files, at: .replacing(id))
        }
      }
    }
  }
}

private struct FileCard: View {
  let context: BlockContext
  let id: BlockID
  let file: FileReference
  @Environment(FolioServices.self) private var services
  @State private var state = Presence.unknown
  @State private var attempt = 0

  private enum Presence: Equatable {
    case unknown, here, elsewhere, fetching
    case failed(AttachmentError)
  }

  var body: some View {
    HStack(spacing: Spacing.space2) {
      Button {
        open()
      } label: {
        FileLabel(file: file, status: status)
      }
      .buttonStyle(.plain)
      .accessibilityHint(Text("Shows the file", tableName: "Blocks"))
      .accessibilityIdentifier(BlocksAccessibilityID.part(.open, id))
      switch state {
      case .elsewhere, .failed:
        IconButton(title: Text("Download", tableName: "Blocks"), systemImage: "arrow.down.circle", identifier: BlocksAccessibilityID.part(.tryAgain, id)) { fetch(thenOpen: false) }
          .foregroundStyle(ShadowColor.textSecondary)
      case .fetching: ProgressView().controlSize(.small)
      case .unknown, .here: EmptyView()
      }
    }
    .modifier(BlockCard())
    .contextMenu { BlockMenuContent(context: context, id: id).shadowMenuContent() }
    .task(id: file.blob) { state = await services.attachments.isHere(file) ? .here : .elsewhere }
    .task(id: attempt) { if attempt > 0 { await load() } }
  }

  private var status: Text? {
    switch state {
    case .unknown, .here: nil
    case .elsewhere: Text("Not on this device yet", tableName: "Blocks")
    case .fetching: Text("Downloading", tableName: "Blocks")
    case .failed(let error): Text(error.message)
    }
  }

  private func open() { state == .here || state == .unknown ? context.surface.quickLook(file) : fetch(thenOpen: true) }

  @State private var opensWhenHere = false

  private func fetch(thenOpen: Bool) {
    guard state != .fetching else { return }
    opensWhenHere = thenOpen
    attempt += 1
  }

  private func load() async {
    state = .fetching
    do {
      _ = try await services.attachments.url(of: file)
      state = .here
      if opensWhenHere { context.surface.quickLook(file) }
    } catch is CancellationError {
      state = .elsewhere
    } catch {
      state = .failed(error as? AttachmentError ?? .unreadable)
    }
  }
}

struct FileLabel: View {
  let file: FileReference
  var status: Text?

  var body: some View {
    HStack(spacing: Spacing.space3) {
      Image(systemName: Self.systemImage(of: file.type)).imageScale(.large).foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space6).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: file.name).shadowFont(.callout).foregroundStyle(ShadowColor.textPrimary).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.leading)
        HStack(spacing: Spacing.space1) {
          Text(verbatim: Int64(file.bytes).formatted(.byteCount(style: .file)))
          if let status {
            Text(verbatim: "·").accessibilityHidden(true)
            status
          }
        }
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
      }
      Spacer(minLength: 0)
    }
    .contentShape(Rectangle())
  }

  static func systemImage(of type: String) -> String {
    guard let type = UTType(type) else { return "doc" }
    let known: [(UTType, String)] = [
      (.pdf, "doc.richtext"), (.image, "photo"), (.movie, "film"), (.audio, "waveform"), (.archive, "doc.zipper"), (.spreadsheet, "tablecells"),
      (.presentation, "rectangle.on.rectangle"), (.sourceCode, "curlybraces"), (.text, "doc.text"),
    ]
    return known.first { type.conforms(to: $0.0) }?.1 ?? "doc"
  }
}
