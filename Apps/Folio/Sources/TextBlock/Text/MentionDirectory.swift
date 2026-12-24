import FolioCore
import Foundation
import Observation
import ShadowSync

/// The pages that the mentions on screen point to, read once and followed, so that every mention shows the title and icon its page has now. One for each open
/// workspace, shared by its windows.
@MainActor
@Observable
final class MentionDirectory {
  private var references: PageReferences?
  private var pictures: [BlobID: MentionPicture] = [:]
  @ObservationIgnored private var wanted: Set<PageID> = []
  @ObservationIgnored private var asked: Set<BlobID> = []
  @ObservationIgnored private var following: Task<Void, Never>?
  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private let attachments: AttachmentStore

  private static let directories = NSMapTable<FolioServices, MentionDirectory>.weakToStrongObjects()
  private static let pictureSide = 128

  static func of(_ services: FolioServices) -> MentionDirectory {
    if let directory = directories.object(forKey: services) { return directory }
    let directory = MentionDirectory(workspace: services.workspace, attachments: services.attachments)
    directories.setObject(directory, forKey: services)
    return directory
  }

  init(workspace: FolioWorkspace, attachments: AttachmentStore) {
    self.workspace = workspace
    self.attachments = attachments
  }

  deinit { following?.cancel() }

  /// How every mention of a text looks now. Read in a view's body, so that the view follows changes.
  func looks(for text: RichText, today: CivilDate) -> [InlineSpan: MentionLook] {
    var looks = [InlineSpan: MentionLook]()
    for span in text.spans where span.style.isMention {
      looks[span] = Self.look(for: span, reference: span.style.target?.page.flatMap { references?[$0] }, today: today) { [pictures] in pictures[$0] }
    }
    return looks
  }

  func follow(_ text: RichText) {
    let new = Set(text.spans.compactMap { $0.style.target?.page }).subtracting(wanted)
    guard !new.isEmpty else { return }
    wanted.formUnion(new)
    following?.cancel()
    let (pages, workspace) = (Array(wanted), workspace)
    following = Task { [weak self] in
      do {
        for try await loaded in workspace.observe(PageReferences.kinds, { reads in try PageReferences.load(pages, in: reads) }) {
          guard let self else { return }
          references = loaded
          fetchPictures()
        }
      } catch {
        // The words a mention was written with stay on screen, and the next new mention asks again.
        self?.wanted = []
      }
    }
  }

  static func look(for span: InlineSpan, reference: PageReference?, today: CivilDate?, picture: (BlobID) -> MentionPicture?) -> MentionLook {
    switch span.style.target {
    case .date(let value): return MentionLook(title: DateText.string(value, today: today), icon: .symbol("calendar", nil))
    case .page, .block:
      guard let reference else { return MentionLook(title: span.text, icon: .symbol(PageIconView.systemImage(of: .page), nil)) }
      guard let page = reference.page, reference.standing != .absent else {
        return MentionLook(title: span.text, icon: .symbol("questionmark.square.dashed", nil), standing: .absent)
      }
      let isPage = if case .page = span.style.target { true } else { false }
      return MentionLook(
        title: isPage ? PageNames.shown(page.title) : span.text, icon: icon(of: page, picture: picture), standing: reference.standing.isTrashed ? .trashed : .live)
    case .url, nil: return MentionLook(title: span.text)
    }
  }

  static func icon(of page: PageSummary, picture: (BlobID) -> MentionPicture?) -> MentionLook.Icon {
    let plain = MentionLook.Icon.symbol(PageIconView.systemImage(of: page.variant.known ?? .page), nil)
    return switch page.icon {
    case .emoji(let text): .emoji(text)
    case .symbol(let name, let color): .symbol(name, color)
    case .image(let blob): picture(blob).map { .picture($0) } ?? plain
    case .unsupported, nil: plain
    }
  }

  private func fetchPictures() {
    for reference in references?.all ?? [] {
      guard case .image(let blob) = reference.page?.icon else { continue }
      guard asked.insert(blob).inserted else { continue }
      let file = FileReference(blob: blob, name: "", type: "public.image", bytes: 0)
      Task { [weak self, attachments] in
        guard let image = try? await attachments.picture(file, longestSide: Self.pictureSide) else {
          self?.asked.remove(blob)
          return
        }
        self?.pictures[blob] = MentionPicture(image: image)
      }
    }
  }
}

nonisolated enum PageNames {
  static func shown(_ title: String) -> String { title.isEmpty ? String(localized: "Untitled", table: "TextBlock") : title }
}

nonisolated extension InlineTarget {
  var page: PageID? {
    switch self {
    case .page(let page), .block(let page, _): page
    case .url, .date: nil
    }
  }
}
