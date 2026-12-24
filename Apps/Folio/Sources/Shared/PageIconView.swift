import FolioCore
import ShadowDesignSystem
import ShadowSync
import SwiftUI

/// A page's icon, or the symbol of its kind when it has none or one this build does not know.
struct PageIconView: View {
  let icon: PageIcon?
  let variant: PageVariant
  var side: CGFloat = 20
  /// Whether there is one that only a newer version can read, where `icon` is nil.
  var isNewer = false
  @Environment(FolioServices.self) private var services

  var body: some View {
    Group {
      switch icon {
      case .emoji(let text): Text(verbatim: text).font(.system(size: side * 0.85))
      case .symbol(let name, let color): symbol(name, FolioPalette.hue(color))
      case .image(let blob):
        AttachmentImage(file: FileReference(blob: blob, name: "", type: "public.image", bytes: 0), side: side, fill: true)
          .clipShape(RoundedRectangle(cornerRadius: side / 5, style: .continuous))
      case nil: symbol(isNewer ? NewerVersion.symbol : Self.systemImage(of: variant), ShadowColor.textSecondary)
      }
    }
    .frame(width: side, height: side)
    .accessibilityHidden(true)
  }

  private func symbol(_ name: String, _ color: some ShapeStyle) -> some View {
    Image(systemName: name).resizable().scaledToFit().padding(side * 0.12).foregroundStyle(color)
  }

  static func systemImage(of variant: PageVariant) -> String {
    switch variant {
    case .page: "doc.text"
    case .folder: "folder"
    case .database: "tablecells"
    }
  }
}
