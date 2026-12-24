import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The picture at the top of a card. It repeats nothing that words do not say, so VoiceOver passes it by.
struct CardPictureView: View {
  let picture: CardPicture
  let height: CGFloat
  /// Shows the whole picture instead of filling the card's width with a part of it.
  let fits: Bool

  var body: some View {
    Group {
      switch picture {
      case .cover(.color(let color)): FolioPalette.cover(color).ground.color.overlay(alignment: .bottom) { FolioPalette.cover(color).accent.color.frame(height: 3) }
      case .cover(.image(let file, let offset)): image(file, from: CGFloat(offset) / 1000)
      case .cover(.unsupported): ShadowColor.surfaceWell
      case .file(let file): image(file, from: 0.5)
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: height)
    .clipped()
    .accessibilityHidden(true)
  }

  private func image(_ file: FileReference, from offset: CGFloat) -> some View {
    // The picture must not make the card wider than its column, so it lies over an area that has the size already.
    ShadowColor.surfaceWell.overlay {
      GeometryReader { proxy in
        AttachmentImage(file: file, side: max(proxy.size.width, height), fill: !fits)
          .frame(width: proxy.size.width, height: fits ? proxy.size.height : Self.filled(file, proxy.size))
          .offset(y: fits ? 0 : (proxy.size.height - Self.filled(file, proxy.size)) * offset)
      }
    }
  }

  /// How high a picture is when it is as wide as the card, never less than the space it has to fill.
  nonisolated static func filled(_ file: FileReference, _ size: CGSize) -> CGFloat {
    guard let width = file.width, let height = file.height, width > 0, height > 0 else { return size.height }
    return max(size.width * CGFloat(height) / CGFloat(width), size.height)
  }
}
