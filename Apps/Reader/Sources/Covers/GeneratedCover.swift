import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct GeneratedCover: View {
  nonisolated static let drawingVersion = 1

  let spec: GenericCoverSpec

  var body: some View {
    GeometryReader { proxy in
      let width = proxy.size.width
      let palette = GeneratedCoverPalette(spec: spec)
      ZStack {
        palette.ground
        switch spec.layout {
        case .frame: FrameLayout(spec: spec, palette: palette, width: width)
        case .band: BandLayout(spec: spec, palette: palette, width: width)
        case .plate: PlateLayout(spec: spec, palette: palette, width: width)
        }
        CoverSpine(palette: palette, width: width)
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
    }
    .aspectRatio(CoverAspect.ratio, contentMode: .fit)
    .environment(\.dynamicTypeSize, .large)
    .accessibilityHidden(true)
  }
}

struct GeneratedCoverPalette {
  let ground: Color
  let ink: Color
  let accent: Color
  let tint: Color
  let onTint: Color

  init(spec: GenericCoverSpec) {
    let pair = CoverPalette.pair(at: spec.paletteIndex)
    ground = pair.ground.color
    ink = pair.ink.color
    accent = pair.accent.color
    tint = pair.tint.color
    onTint = pair.onTint.color
  }

  nonisolated static var isSchemeIndependent: Bool {
    let tokens: [ShadowColorToken] = CoverPalette.all.flatMap { pair -> [ShadowColorToken] in [pair.ground, pair.ink, pair.accent, pair.tint, pair.onTint] }
    return tokens.allSatisfy(isConstant)
  }

  private nonisolated static func isConstant(_ token: ShadowColorToken) -> Bool {
    let light: ShadowRGBA = token.light
    return light == token.dark && light == token.lightIncreased && light == token.darkIncreased
  }
}

extension CoverOrnament {
  var systemImage: String {
    switch self {
    case .sea: "water.waves"
    case .space: "sparkles"
    case .forest: "leaf"
    case .city: "building.2"
    case .love: "heart"
    case .war: "shield"
    case .magic: "wand.and.stars"
    case .mystery: "eye"
    case .tech: "cpu"
    case .plain: "seal"
    }
  }
}

private struct CoverTitle: View {
  let title: TitleLayout
  let size: CGFloat
  let color: Color
  let alignment: HorizontalAlignment

  var body: some View {
    let font = Font.system(size: size * title.scale, weight: .semibold, design: .serif)
    if title.isVertical {
      HStack(alignment: .top, spacing: size * 0.2) {
        ForEach(Array(title.lines.enumerated().reversed()), id: \.offset) { _, line in
          VStack(spacing: 0) {
            ForEach(Array(line.enumerated()), id: \.offset) { _, character in Text(verbatim: String(character)) }
          }
        }
      }
      .font(font)
      .foregroundStyle(color)
    } else {
      VStack(alignment: alignment, spacing: size * 0.08) {
        ForEach(Array(title.lines.enumerated()), id: \.offset) { _, line in
          Text(verbatim: line).lineLimit(1).minimumScaleFactor(0.5).allowsTightening(true)
        }
      }
      .font(font)
      .foregroundStyle(color)
      .multilineTextAlignment(alignment == .leading ? .leading : .center)
    }
  }
}

private struct CoverAuthor: View {
  let author: String
  let width: CGFloat
  let color: Color

  var body: some View {
    if !author.isEmpty {
      Text(verbatim: author.uppercased())
        .font(.system(size: width * 0.052, weight: .medium, design: .serif))
        .tracking(width * 0.006)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(color)
    }
  }
}

private struct CoverOrnamentMark: View {
  let ornament: CoverOrnament
  let size: CGFloat
  let color: Color

  var body: some View {
    Image(systemName: ornament.systemImage)
      .font(.system(size: size, weight: .light))
      .foregroundStyle(color)
  }
}

private struct CoverSpine: View {
  let palette: GeneratedCoverPalette
  let width: CGFloat

  var body: some View {
    HStack(spacing: 0) {
      LinearGradient(colors: [palette.ink.opacity(0.22), palette.ink.opacity(0.04)], startPoint: .leading, endPoint: .trailing)
        .frame(width: width * 0.045)
      palette.ground.opacity(0.35).frame(width: max(0.5, width * 0.006))
      Spacer(minLength: 0)
    }
  }
}

private struct FrameLayout: View {
  let spec: GenericCoverSpec
  let palette: GeneratedCoverPalette
  let width: CGFloat

  var body: some View {
    ZStack {
      Rectangle().strokeBorder(palette.accent, lineWidth: max(1, width * 0.014)).padding(width * 0.07)
      Rectangle().strokeBorder(palette.accent.opacity(0.6), lineWidth: max(0.5, width * 0.004)).padding(width * 0.1)
      VStack(spacing: width * 0.05) {
        Spacer(minLength: 0)
        CoverOrnamentMark(ornament: spec.ornament, size: width * 0.15, color: palette.accent)
        CoverTitle(title: spec.title, size: width * 0.11, color: palette.onTint, alignment: .center)
          .padding(.vertical, width * 0.05)
          .padding(.horizontal, width * 0.04)
          .frame(maxWidth: .infinity)
          .background(palette.tint)
        Spacer(minLength: 0)
        CoverAuthor(author: spec.author, width: width, color: palette.ink)
      }
      .padding(.horizontal, width * 0.14)
      .padding(.vertical, width * 0.16)
    }
  }
}

private struct BandLayout: View {
  let spec: GenericCoverSpec
  let palette: GeneratedCoverPalette
  let width: CGFloat

  var body: some View {
    let height = width * CoverAspect.heightPerWidth
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: width * 0.06) {
        ForEach(0..<3, id: \.self) { _ in CoverOrnamentMark(ornament: spec.ornament, size: width * 0.09, color: palette.accent) }
      }
      .frame(maxWidth: .infinity)
      .frame(height: height * 0.26)
      Rectangle().fill(palette.accent).frame(height: max(1, width * 0.012))
      CoverTitle(title: spec.title, size: width * 0.1, color: palette.onTint, alignment: .leading)
        .padding(.horizontal, width * 0.1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height * 0.38)
        .background(palette.tint)
      Rectangle().fill(palette.accent).frame(height: max(1, width * 0.012))
      Spacer(minLength: 0)
      CoverAuthor(author: spec.author, width: width, color: palette.ink)
        .padding(.horizontal, width * 0.1)
        .padding(.bottom, width * 0.12)
    }
    .padding(.top, width * 0.06)
  }
}

private struct PlateLayout: View {
  let spec: GenericCoverSpec
  let palette: GeneratedCoverPalette
  let width: CGFloat

  var body: some View {
    let height = width * CoverAspect.heightPerWidth
    ZStack {
      VStack(spacing: width * 0.12) {
        ForEach(0..<6, id: \.self) { row in
          HStack(spacing: width * 0.14) {
            ForEach(0..<4, id: \.self) { _ in CoverOrnamentMark(ornament: spec.ornament, size: width * 0.07, color: palette.accent.opacity(0.35)) }
          }
          .offset(x: row.isMultiple(of: 2) ? 0 : width * 0.1)
        }
      }
      .frame(width: width, height: height)
      .clipped()
      VStack(spacing: width * 0.05) {
        CoverOrnamentMark(ornament: spec.ornament, size: width * 0.1, color: palette.onTint.opacity(0.8))
        CoverTitle(title: spec.title, size: width * 0.11, color: palette.onTint, alignment: .center)
      }
      .padding(width * 0.07)
      .frame(width: width * 0.74, height: height * 0.48)
      .background(palette.tint, in: RoundedRectangle(cornerRadius: width * 0.04, style: .continuous))
      .overlay { RoundedRectangle(cornerRadius: width * 0.04, style: .continuous).strokeBorder(palette.accent, lineWidth: max(1, width * 0.012)) }
      VStack {
        Spacer(minLength: 0)
        CoverAuthor(author: spec.author, width: width, color: palette.ink)
          .padding(.horizontal, width * 0.04)
          .padding(.vertical, width * 0.015)
          .background(palette.ground)
          .padding(.bottom, width * 0.09)
      }
    }
  }
}

#if DEBUG
  private enum GeneratedCoverPreview {
    static func spec(_ id: String, title: String, author: String?, tag: String?) -> GenericCoverSpec? {
      NovelID(id).map { GenericCoverSpec(novelID: $0, title: title, author: author, firstTag: tag) }
    }

    static func first(_ layout: CoverLayout, title: String, author: String?, tag: String?) -> GenericCoverSpec? {
      (0..<200).lazy.compactMap { spec("preview-\($0)", title: title, author: author, tag: tag) }.first { $0.layout == layout }
    }
  }

  #Preview("Generated layouts") {
    HStack(spacing: Spacing.space3) {
      ForEach(CoverLayout.allCases, id: \.self) { layout in
        if let spec = GeneratedCoverPreview.first(layout, title: "The Lighthouse Clockmaker", author: "Mara Venn", tag: "Sea") {
          GeneratedCover(spec: spec).frame(width: 120).clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
      }
    }
    .padding(Spacing.space4)
  }
#endif
