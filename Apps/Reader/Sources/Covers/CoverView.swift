import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct CoverView: View {
  let request: CoverRequest
  var badges: CoverBadges = .none
  var cornerRadius: CGFloat = Radius.lg

  @Environment(CoverRepository.self) private var covers: CoverRepository?
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    Color.clear
      .aspectRatio(CoverAspect.ratio, contentMode: .fit)
      .overlay {
        GeometryReader { proxy in
          if proxy.size.width > 0 {
            CoverArt(request: request, covers: covers, pixels: CoverPixels(points: proxy.size.width, scale: displayScale), scale: displayScale)
              .frame(width: proxy.size.width, height: proxy.size.height)
          } else {
            GeneratedCover(spec: request.spec)
          }
        }
      }
      .clipShape(shape)
      .overlay { shape.strokeBorder(ShadowColor.borderSubtle, lineWidth: 0.5) }
      .overlay(alignment: .topTrailing) { CoverBadgeStack(badges: badges).padding(Spacing.space1) }
      .accessibilityHidden(true)
  }
}

extension View {
  func readerCovers(_ covers: CoverRepository) -> some View {
    environment(covers)
  }
}

private struct CoverArt: View {
  let request: CoverRequest
  let covers: CoverRepository?
  let pixels: CoverPixels
  let scale: CGFloat

  @State private var bitmap: CoverBitmap?

  var body: some View {
    ZStack {
      if let bitmap {
        Image(decorative: bitmap.image, scale: scale).resizable().scaledToFill()
      } else {
        GeneratedCover(spec: request.spec)
      }
    }
    .clipped()
    .task(id: Load(request: request, pixels: pixels, revision: covers?.revision(of: request.novel))) {
      guard let covers else { return }
      if let cached = covers.cached(request, pixels: pixels) { bitmap = cached }
      if let loaded = await covers.load(request, pixels: pixels, scale: scale), !Task.isCancelled { bitmap = loaded }
    }
  }

  private struct Load: Hashable {
    let request: CoverRequest
    let pixels: CoverPixels
    let revision: CoverRevision?
  }
}

private struct CoverBadgeStack: View {
  let badges: CoverBadges

  var body: some View {
    VStack(alignment: .trailing, spacing: Spacing.space1) {
      if let count = badges.newChapters {
        Text("+\(count)", tableName: "Covers")
          .shadowFont(.caption2)
          .fontWeight(.bold)
          .monospacedDigit()
          .foregroundStyle(ShadowColor.onAccent)
          .padding(.horizontal, Spacing.space2)
          .padding(.vertical, Spacing.space05)
          .background(ShadowColor.accent, in: Capsule())
      }
      if !badges.isOnDevice {
        Image(systemName: "icloud.and.arrow.down")
          .shadowFont(.caption2)
          .fontWeight(.semibold)
          .foregroundStyle(ShadowColor.textSecondary)
          .padding(Spacing.space1)
          .background(ShadowColor.surfaceCard, in: Circle())
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.large)
  }
}

#if DEBUG
  #Preview("Covers with badges") {
    let ids = ["preview-frame", "preview-band", "preview-plate", "preview-four"]
    HStack(spacing: Spacing.space3) {
      ForEach(ids, id: \.self) { id in
        if let novel = NovelID(id) {
          CoverView(
            request: CoverRequest(novel: novel, title: "Salt & Static", author: "Ines Okafor", firstTag: "Sci-fi", revision: nil),
            badges: CoverBadges(newChapters: id == ids[0] ? 6 : nil, isOnDevice: id != ids[1])
          )
          .frame(width: 110)
        }
      }
    }
    .padding(Spacing.space4)
    .readerCovers(.generatedOnly())
  }

  #Preview("Supplied cover") {
    if let novel = NovelID("preview-supplied") {
      CoverView(request: CoverRequest(novel: novel, title: "Paper Moons", author: "J. Halloran", firstTag: nil, revision: nil))
        .frame(width: 160)
        .padding(Spacing.space4)
        .readerCovers(CoverRepository(supplied: PreviewCoverImages(), disk: nil))
    }
  }

  nonisolated private struct PreviewCoverImages: CoverImageSource {
    func artwork(for novel: NovelID) async -> CoverArtwork? { CoverArtwork(novel: novel, digest: "preview") }

    func data(of artwork: CoverArtwork) async -> Data? {
      guard let novel = NovelID("preview-art") else { return nil }
      let spec = GenericCoverSpec(novelID: novel, title: "Paper Moons", author: "J. Halloran", firstTag: "Love")
      let image = await MainActor.run { GeneratedCoverRenderer.render(spec, pixels: CoverPixels(width: 600, height: 800), scale: 2) }
      return image.flatMap(CoverEncoding.jpeg.encode)
    }
  }
#endif
