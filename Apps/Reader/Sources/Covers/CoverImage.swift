import SwiftUI

/// Fills a cover's frame with the whole picture: one of another shape sits over a blurred copy of itself, since a crop can cut off the title drawn on it.
struct CoverImage: View {
  let image: CGImage
  let scale: CGFloat

  private var picture: some View { Image(decorative: image, scale: scale).resizable() }

  private var fillsFrame: Bool { abs(CGFloat(image.width) / CGFloat(max(image.height, 1)) - CoverAspect.ratio) < 0.02 }

  var body: some View {
    if fillsFrame {
      picture.scaledToFill()
    } else {
      Color.clear
        .overlay { picture.scaledToFill().blur(radius: 12, opaque: true) }
        .overlay { picture.scaledToFit() }
        .clipped()
    }
  }
}
