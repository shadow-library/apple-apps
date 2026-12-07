import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum IconError: Error, CustomStringConvertible {
  case unreadableTokens(reason: String)
  case unknownToken(String)
  case invalidColor(String, token: String)
  case renderFailed(app: String)
  case writeFailed(path: String)

  var description: String {
    switch self {
    case .unreadableTokens(let reason): "Cannot read Design/tokens.json: \(reason)"
    case .unknownToken(let name): "Design/tokens.json has no colour token \(name)"
    case .invalidColor(let value, let token): "\(token) resolves to \"\(value)\", which is not a #rrggbb colour"
    case .renderFailed(let app): "Could not draw the icon of \(app)"
    case .writeFailed(let path): "Could not write \(path)"
    }
  }
}

enum Mark {
  /// The book of the web apps' icons (`platform/apps/web-novel-web/public/icons/icon.svg`), on its 512-unit grid with y pointing down. Its page
  /// curl is redrawn as one half circle under the spine: the web path's curl crosses the cover's corner and leaves a lump at icon sizes.
  case book
  case letter(String)
}

struct Palette {
  let top: String
  let bottom: String
  let ink: String
  let darkTop: String
  let darkBottom: String
}

struct AppIcon {
  let app: String
  let mark: Mark
  let palette: Palette
}

enum Variant {
  case light
  case dark
  case tinted
  case mac
}

struct ColorTokens {
  private let values: [String: String]

  init(contentsOf url: URL) throws(IconError) {
    struct File: Decodable {
      struct Group: Decodable { let tokens: [Token] }
      struct Token: Decodable {
        let name: String
        let value: Value
      }
      enum Value: Decodable {
        case shared(String)
        case light(String)

        init(from decoder: any Decoder) throws {
          let container = try decoder.singleValueContainer()
          if let value = try? container.decode(String.self) {
            self = .shared(value)
            return
          }
          let themed = try container.decode([String: String].self)
          guard let light = themed["light"] else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Themed values need light") }
          self = .light(light)
        }

        var light: String {
          switch self {
          case .shared(let value), .light(let value): value
          }
        }
      }
      let color: Group
    }
    do {
      let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
      values = Dictionary(file.color.tokens.map { ($0.name, $0.value.light) }) { $1 }
    } catch {
      throw .unreadableTokens(reason: error.localizedDescription)
    }
  }

  func color(_ name: String) throws(IconError) -> CGColor {
    var current = name
    var seen: Set<String> = []
    while let value = values[current], seen.insert(current).inserted {
      guard value.hasPrefix("{"), value.hasSuffix("}") else { return try Self.parse(value, token: name) }
      current = String(value.dropFirst().dropLast())
    }
    throw .unknownToken(current)
  }

  private static func parse(_ hex: String, token: String) throws(IconError) -> CGColor {
    guard hex.count == 7, hex.hasPrefix("#"), let rgb = UInt32(hex.dropFirst(), radix: 16) else { throw .invalidColor(hex, token: token) }
    let channel = { (shift: UInt32) in CGFloat((rgb >> shift) & 0xff) / 255 }
    return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
  }
}

enum Geometry {
  static let grid: CGFloat = 512
  static let bookStroke: CGFloat = 36
  /// The thinnest line, in pixels, a small Mac size keeps, so the book does not fade out at 16 and 32 points.
  static let minimumStroke: CGFloat = 1.25
  /// Apple's macOS icon template: an 824-unit body on a 1024-unit canvas, its corners a continuous curve, with a soft shadow below.
  static let macBody: CGFloat = 824.0 / 1024
  static let macExponent: CGFloat = 5
  static let macShadowOffset: CGFloat = 10.0 / 1024
  static let macShadowBlur: CGFloat = 20.0 / 1024
  static let macShadowAlpha: CGFloat = 0.3

  static func book() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 150, y: 366))
    path.addLine(to: CGPoint(x: 150, y: 170))
    path.addArc(tangent1End: CGPoint(x: 150, y: 118), tangent2End: CGPoint(x: 202, y: 118), radius: 52)
    path.addLine(to: CGPoint(x: 362, y: 118))
    path.addLine(to: CGPoint(x: 362, y: 394))
    path.addLine(to: CGPoint(x: 178, y: 394))
    path.addArc(tangent1End: CGPoint(x: 150, y: 394), tangent2End: CGPoint(x: 150, y: 366), radius: 28)
    path.addArc(tangent1End: CGPoint(x: 150, y: 338), tangent2End: CGPoint(x: 178, y: 338), radius: 28)
    path.addLine(to: CGPoint(x: 362, y: 338))
    return path
  }

  static func squircle(in rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    let steps = 720
    for step in 0...steps {
      let angle = CGFloat(step) / CGFloat(steps) * 2 * .pi
      let (cosine, sine) = (cos(angle), sin(angle))
      let x = pow(abs(cosine), 2 / macExponent) * (cosine < 0 ? -1 : 1)
      let y = pow(abs(sine), 2 / macExponent) * (sine < 0 ? -1 : 1)
      let point = CGPoint(x: rect.midX + x * rect.width / 2, y: rect.midY + y * rect.height / 2)
      if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.closeSubpath()
    return path
  }
}

struct Renderer {
  let tokens: ColorTokens

  func png(of icon: AppIcon, variant: Variant, side: Int) throws(IconError) -> Data {
    let size = CGFloat(side)
    let alpha = variant == .light ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
    guard
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue)
    else { throw .renderFailed(app: icon.app) }
    context.interpolationQuality = .high
    context.setShouldAntialias(true)

    let canvas = CGRect(x: 0, y: 0, width: size, height: size)
    switch variant {
    case .light:
      try fill(canvas, clip: nil, top: icon.palette.top, bottom: icon.palette.bottom, in: context, app: icon.app)
      try draw(icon, in: canvas, ink: .token(icon.palette.ink), context: context)
    case .dark:
      try draw(icon, in: canvas, ink: .gradient(icon.palette.darkTop, icon.palette.darkBottom), context: context)
    case .tinted:
      try draw(icon, in: canvas, ink: .white, context: context)
    case .mac:
      let inset = size * (1 - Geometry.macBody) / 2
      let body = canvas.insetBy(dx: inset, dy: inset)
      let shape = Geometry.squircle(in: body)
      context.saveGState()
      context.setShadow(
        offset: CGSize(width: 0, height: -size * Geometry.macShadowOffset), blur: size * Geometry.macShadowBlur,
        color: CGColor(gray: 0, alpha: Geometry.macShadowAlpha))
      context.addPath(shape)
      context.setFillColor(try tokens.color(icon.palette.bottom))
      context.fillPath()
      context.restoreGState()
      try fill(body, clip: shape, top: icon.palette.top, bottom: icon.palette.bottom, in: context, app: icon.app)
      try draw(icon, in: body, ink: .token(icon.palette.ink), context: context)
    }

    let data = NSMutableData()
    guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
      throw .renderFailed(app: icon.app)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw .renderFailed(app: icon.app) }
    return data as Data
  }

  private enum Ink {
    case token(String)
    case gradient(String, String)
    case white
  }

  private func fill(_ rect: CGRect, clip: CGPath?, top: String, bottom: String, in context: CGContext, app: String) throws(IconError) {
    guard
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let gradient = CGGradient(colorsSpace: space, colors: [try tokens.color(top), try tokens.color(bottom)] as CFArray, locations: [0, 1])
    else { throw .renderFailed(app: app) }
    context.saveGState()
    if let clip {
      context.addPath(clip)
      context.clip()
    }
    context.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
    context.restoreGState()
  }

  private func draw(_ icon: AppIcon, in rect: CGRect, ink: Ink, context: CGContext) throws(IconError) {
    let outline: CGPath
    switch icon.mark {
    case .book:
      let scale = rect.width / Geometry.grid
      let width = max(Geometry.bookStroke * scale, Geometry.minimumStroke) / scale
      var transform = CGAffineTransform(translationX: rect.minX, y: rect.maxY).scaledBy(x: scale, y: -scale)
      let stroked = Geometry.book().copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
      guard let placed = stroked.copy(using: &transform) else { throw .renderFailed(app: icon.app) }
      outline = placed
    case .letter(let glyph):
      guard let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, rect.width * 0.56, nil) else { throw .renderFailed(app: icon.app) }
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: glyph, attributes: [.init(kCTFontAttributeName as String): font]))
      let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
      let path = CGMutablePath()
      for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
        for (glyph, position) in zip(glyphs, positions) {
          let origin = CGAffineTransform(
            translationX: rect.midX - bounds.width / 2 - bounds.minX + position.x, y: rect.midY - bounds.height / 2 - bounds.minY + position.y)
          var placement = origin
          if let shape = CTFontCreatePathForGlyph(font, glyph, &placement) { path.addPath(shape) }
        }
      }
      outline = path
    }
    context.saveGState()
    context.addPath(outline)
    switch ink {
    case .token(let name):
      context.setFillColor(try tokens.color(name))
      context.fillPath()
    case .white:
      context.setFillColor(CGColor(gray: 1, alpha: 1))
      context.fillPath()
    case .gradient(let top, let bottom):
      context.clip()
      try fill(outline.boundingBoxOfPath, clip: nil, top: top, bottom: bottom, in: context, app: icon.app)
    }
    context.restoreGState()
  }
}

enum Catalog {
  static let info = #"  "info" : {\#n    "author" : "xcode",\#n    "version" : 1\#n  }"#

  static let root = "{\n\(info)\n}\n"

  struct Image {
    let filename: String
    let lines: [String]
  }

  static let macSizes = [16, 32, 128, 256, 512]

  static var images: [Image] {
    var images = [
      Image(filename: "AppIcon-1024.png", lines: [#""idiom" : "universal""#, #""platform" : "ios""#, #""size" : "1024x1024""#]),
      Image(
        filename: "AppIcon-dark-1024.png",
        lines: [
          #""appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ]"#, #""idiom" : "universal""#, #""platform" : "ios""#,
          #""size" : "1024x1024""#,
        ]),
      Image(
        filename: "AppIcon-tinted-1024.png",
        lines: [
          #""appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ]"#, #""idiom" : "universal""#, #""platform" : "ios""#,
          #""size" : "1024x1024""#,
        ]),
    ]
    for points in macSizes {
      for scale in [1, 2] {
        images.append(
          Image(
            filename: "AppIcon-mac-\(points * scale).png",
            lines: [#""idiom" : "mac""#, #""scale" : "\#(scale)x""#, #""size" : "\#(points)x\#(points)""#]))
      }
    }
    return images
  }

  static var appIconSet: String {
    let entries = images.map { image in
      let lines = ([#""filename" : "\#(image.filename)""#] + image.lines).map { "      \($0)" }.joined(separator: ",\n")
      return "    {\n\(lines)\n    }"
    }
    return "{\n  \"images\" : [\n\(entries.joined(separator: ",\n"))\n  ],\n\(info)\n}\n"
  }

  static var macPixelSizes: [Int] { Array(Set(macSizes.flatMap { [$0, $0 * 2] })).sorted() }
}

let icons = [
  AppIcon(
    app: "NovelForge", mark: .book,
    palette: Palette(top: "indigo-500", bottom: "indigo-700", ink: "on-accent", darkTop: "indigo-200", darkBottom: "indigo-400")),
  AppIcon(
    app: "Memoir", mark: .letter("M"),
    palette: Palette(top: "success-solid", bottom: "green-800", ink: "success-on-solid", darkTop: "green-200", darkBottom: "green-400")),
  AppIcon(
    app: "Reader", mark: .book,
    palette: Palette(top: "indigo-500", bottom: "indigo-900", ink: "on-accent", darkTop: "indigo-300", darkBottom: "indigo-500")),
]

func write(_ data: Data, to url: URL) throws(IconError) {
  do {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
  } catch {
    throw .writeFailed(path: url.path)
  }
}

func clearImages(in set: URL) throws(IconError) {
  do {
    let files = (try? FileManager.default.contentsOfDirectory(at: set, includingPropertiesForKeys: nil)) ?? []
    for file in files where file.pathExtension == "png" { try FileManager.default.removeItem(at: file) }
  } catch {
    throw .writeFailed(path: set.path)
  }
}

do {
  let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
  let renderer = Renderer(tokens: try ColorTokens(contentsOf: root.appending(path: "Design/tokens.json")))
  for icon in icons {
    let catalog = root.appending(path: "Apps/\(icon.app)/Resources/Assets.xcassets")
    let set = catalog.appending(path: "AppIcon.appiconset")
    try clearImages(in: set)
    try write(Data(Catalog.root.utf8), to: catalog.appending(path: "Contents.json"))
    try write(Data(Catalog.appIconSet.utf8), to: set.appending(path: "Contents.json"))
    try write(try renderer.png(of: icon, variant: .light, side: 1024), to: set.appending(path: "AppIcon-1024.png"))
    try write(try renderer.png(of: icon, variant: .dark, side: 1024), to: set.appending(path: "AppIcon-dark-1024.png"))
    try write(try renderer.png(of: icon, variant: .tinted, side: 1024), to: set.appending(path: "AppIcon-tinted-1024.png"))
    for side in Catalog.macPixelSizes {
      try write(try renderer.png(of: icon, variant: .mac, side: side), to: set.appending(path: "AppIcon-mac-\(side).png"))
    }
    print("Wrote \(set.path)")
  }
} catch {
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(1)
}
