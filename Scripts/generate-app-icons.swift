import CoreGraphics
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
    case .unreadableTokens(let reason): "Cannot read ShadowKit's Design/tokens.json: \(reason)"
    case .unknownToken(let name): "ShadowKit's Design/tokens.json has no colour token \(name)"
    case .invalidColor(let value, let token): "\(token) resolves to \"\(value)\", which is not a #rrggbb colour"
    case .renderFailed(let app): "Could not draw the icon of \(app)"
    case .writeFailed(let path): "Could not write \(path)"
    }
  }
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

  func color(_ name: String, alpha: CGFloat = 1) throws(IconError) -> CGColor {
    var current = name
    var seen: Set<String> = []
    while let value = values[current], seen.insert(current).inserted {
      guard value.hasPrefix("{"), value.hasSuffix("}") else { return try Self.parse(value, token: name, alpha: alpha) }
      current = String(value.dropFirst().dropLast())
    }
    throw .unknownToken(current)
  }

  private static func parse(_ hex: String, token: String, alpha: CGFloat) throws(IconError) -> CGColor {
    guard hex.count == 7, hex.hasPrefix("#"), let rgb = UInt32(hex.dropFirst(), radix: 16) else { throw .invalidColor(hex, token: token) }
    let channel = { (shift: UInt32) in CGFloat((rgb >> shift) & 0xff) / 255 }
    return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
  }
}

enum Variant {
  case light
  case dark
  case tinted
  case mac
}

/// Which colour a shape takes; each variant resolves it (`Palette`), so one drawing serves light, dark, tinted and the Mac.
enum Paint {
  case ink
  case secondary
  case accent(light: String, dark: String, gray: CGFloat)
  case glow(light: String, dark: String)
}

struct Shape {
  let path: CGPath
  let paint: Paint
  /// Left out of the smallest Mac sizes, where it would blur into the mark.
  var isDetail = false
}

/// One indigo behind every app, so the family reads as one brand and the marks tell the apps apart.
enum Brand {
  static let backgroundTop = "indigo-500"
  static let backgroundBottom = "indigo-800"
  static let smallestDetailedSide = 64
}

struct Palette {
  let inkTop: String
  let inkBottom: String
  let secondary: String
  let darkInkTop: String
  let darkInkBottom: String
  let darkSecondary: String
}

struct AppIcon {
  let app: String
  let palette: Palette
  let shapes: [Shape]
  var hasWelcome = true
  /// A diagonal or open mark looks smaller than a solid one of the same box, so it is drawn larger to match its siblings.
  var weight: CGFloat = 1
}

/// Every mark is drawn on a 1024-unit canvas with y pointing down, then fitted into `Layout.box` and centred.
enum Draw {
  static func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
  }

  static func polygon(_ points: [CGPoint], rounding: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: points)
    path.closeSubpath()
    guard rounding > 0 else { return path }
    return path.union(path.copy(strokingWithWidth: rounding * 2, lineCap: .round, lineJoin: .round, miterLimit: 10))
  }

  static func stroke(_ path: CGPath, width: CGFloat) -> CGPath {
    path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
  }

  static func transformed(_ path: CGPath, _ transform: CGAffineTransform) -> CGPath {
    var transform = transform
    return path.copy(using: &transform) ?? path
  }

  static func sparkle(center: CGPoint, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let waist = radius * 0.18
    let points = (0..<4).map { index -> (CGPoint, CGPoint) in
      let angle = CGFloat(index) * .pi / 2 - .pi / 2
      let tip = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
      let next = angle + .pi / 4
      return (tip, CGPoint(x: center.x + cos(next) * waist, y: center.y + sin(next) * waist))
    }
    path.move(to: points[0].0)
    for (index, point) in points.enumerated() {
      let following = points[(index + 1) % 4].0
      path.addQuadCurve(to: following, control: point.1)
    }
    path.closeSubpath()
    return path
  }
}

enum Marks {
  /// Reader: two books standing and a third leaning on them, the reader's own shelf.
  static func shelf() -> [Shape] {
    let tall = CGRect(x: 300, y: 290, width: 112, height: 470)
    let short = CGRect(x: 428, y: 362, width: 96, height: 398)
    let lean = CGAffineTransform(translationX: 668, y: 760).rotated(by: -20 * .pi / 180)
    let leaning = Draw.transformed(Draw.roundedRect(CGRect(x: 0, y: -432, width: 112, height: 432), radius: 20), lean)
    let leaningBand = Draw.transformed(CGPath(rect: CGRect(x: 0, y: -380, width: 112, height: 22), transform: nil), lean)
    return [
      Shape(path: Draw.roundedRect(tall, radius: 20), paint: .ink),
      Shape(path: Draw.roundedRect(short, radius: 20), paint: .ink),
      Shape(path: leaning, paint: .ink),
      Shape(path: CGPath(rect: CGRect(x: tall.minX, y: 344, width: tall.width, height: 40), transform: nil), paint: .accent(light: "red-500", dark: "red-400", gray: 0.55)),
      Shape(path: CGPath(rect: CGRect(x: tall.minX, y: 680, width: tall.width, height: 18), transform: nil), paint: .secondary, isDetail: true),
      Shape(path: CGPath(rect: CGRect(x: short.minX, y: 412, width: short.width, height: 18), transform: nil), paint: .secondary, isDetail: true),
      Shape(path: CGPath(rect: CGRect(x: short.minX, y: 690, width: short.width, height: 18), transform: nil), paint: .secondary, isDetail: true),
      Shape(path: leaningBand, paint: .secondary, isDetail: true),
    ]
  }

  /// Novel Forge: a quill whose nib glows like metal on the forge.
  static func quill() -> [Shape] {
    let vane = CGMutablePath()
    vane.move(to: CGPoint(x: 0, y: -150))
    vane.addCurve(to: CGPoint(x: -64, y: -560), control1: CGPoint(x: -100, y: -270), control2: CGPoint(x: -118, y: -460))
    vane.addCurve(to: CGPoint(x: 44, y: -660), control1: CGPoint(x: -30, y: -625), control2: CGPoint(x: 10, y: -660))
    vane.addCurve(to: CGPoint(x: 76, y: -360), control1: CGPoint(x: 86, y: -610), control2: CGPoint(x: 108, y: -480))
    vane.addCurve(to: CGPoint(x: 0, y: -150), control1: CGPoint(x: 56, y: -270), control2: CGPoint(x: 24, y: -190))
    vane.closeSubpath()
    let notches = [
      Draw.polygon([CGPoint(x: -140, y: -300), CGPoint(x: -36, y: -352), CGPoint(x: -140, y: -330)], rounding: 0),
      Draw.polygon([CGPoint(x: -150, y: -430), CGPoint(x: -44, y: -480), CGPoint(x: -150, y: -458)], rounding: 0),
      Draw.polygon([CGPoint(x: 150, y: -440), CGPoint(x: 40, y: -505), CGPoint(x: 150, y: -470)], rounding: 0),
    ]
    let feather = notches.reduce(vane as CGPath) { $0.subtracting($1) }
    let barrel = Draw.polygon([CGPoint(x: 0, y: 0), CGPoint(x: -20, y: -170), CGPoint(x: 20, y: -170)], rounding: 6)
    let shaft = CGMutablePath()
    shaft.move(to: CGPoint(x: 0, y: -160))
    shaft.addQuadCurve(to: CGPoint(x: 30, y: -630), control: CGPoint(x: 2, y: -420))
    let pose = CGAffineTransform(translationX: 412, y: 860).rotated(by: 34 * .pi / 180)
    let tip = CGPoint(x: 0, y: 0).applying(pose)
    let ember = CGRect(x: tip.x - 34, y: tip.y - 34, width: 68, height: 68)
    return [
      Shape(path: Draw.transformed(feather, pose), paint: .ink),
      Shape(path: Draw.transformed(barrel, pose), paint: .ink),
      Shape(path: Draw.transformed(Draw.stroke(shaft, width: 14), pose).intersection(Draw.transformed(feather, pose)), paint: .secondary, isDetail: true),
      Shape(path: CGPath(ellipseIn: ember.insetBy(dx: -90, dy: -90), transform: nil), paint: .glow(light: "amber-400", dark: "amber-300"), isDetail: true),
      Shape(path: CGPath(ellipseIn: ember, transform: nil), paint: .accent(light: "amber-400", dark: "amber-300", gray: 0.9)),
      Shape(path: Draw.sparkle(center: CGPoint(x: tip.x - 96, y: tip.y - 40), radius: 46), paint: .accent(light: "amber-300", dark: "amber-200", gray: 0.9), isDetail: true),
    ]
  }

  /// Accrue: coins stacking higher from left to right, the newest one gold.
  static func coins() -> [Shape] {
    let (width, height, gap, radius): (CGFloat, CGFloat, CGFloat, CGFloat) = (188, 88, 20, 34)
    func coin(_ stack: Int, _ level: Int) -> CGPath {
      let origin = CGPoint(x: CGFloat(stack) * (width + 30), y: -CGFloat(level) * (height + gap))
      return Draw.roundedRect(CGRect(origin: origin, size: CGSize(width: width, height: height)), radius: radius)
    }
    let first = (0..<2).map { Shape(path: coin(0, $0), paint: .secondary) }
    let second = (0..<3).map { Shape(path: coin(1, $0), paint: .ink) }
    let third = (0..<4).map { Shape(path: coin(2, $0), paint: .ink) }
    return first + second + third + [Shape(path: coin(2, 4), paint: .accent(light: "amber-400", dark: "amber-300", gray: 0.8))]
  }

  /// Folio: a sheet with a turned corner lying on the one before it, its first block marked.
  static func sheets() -> [Shape] {
    let sheet = CGRect(x: 330, y: 260, width: 400, height: 520)
    let fold: CGFloat = 132
    let back = Draw.transformed(
      Draw.roundedRect(CGRect(x: -200, y: -260, width: 400, height: 520), radius: 44), CGAffineTransform(translationX: 462, y: 536).rotated(by: -9 * .pi / 180))
    let outline = [
      CGPoint(x: sheet.minX + 40, y: sheet.minY + 40), CGPoint(x: sheet.maxX - fold, y: sheet.minY + 40), CGPoint(x: sheet.maxX - 40, y: sheet.minY + fold),
      CGPoint(x: sheet.maxX - 40, y: sheet.maxY - 40), CGPoint(x: sheet.minX + 40, y: sheet.maxY - 40),
    ]
    let front = Draw.polygon(outline, rounding: 40)
    let gap = Draw.polygon(outline, rounding: 58)
    let corner = Draw.polygon(
      [
        CGPoint(x: sheet.maxX - fold + 8, y: sheet.minY + 40), CGPoint(x: sheet.maxX - 40, y: sheet.minY + fold - 8),
        CGPoint(x: sheet.maxX - fold + 8, y: sheet.minY + fold - 8),
      ], rounding: 16)
    func line(_ y: CGFloat, _ width: CGFloat) -> CGPath {
      Draw.roundedRect(CGRect(x: sheet.minX + 68, y: y, width: width, height: 30), radius: 15)
    }
    return [
      Shape(path: back.subtracting(gap), paint: .secondary),
      Shape(path: front, paint: .ink),
      Shape(path: corner, paint: .secondary),
      Shape(path: Draw.roundedRect(CGRect(x: sheet.minX + 68, y: 456, width: 88, height: 88), radius: 22), paint: .accent(light: "green-500", dark: "green-400", gray: 0.65)),
      Shape(path: Draw.roundedRect(CGRect(x: 510, y: 485, width: 130, height: 30), radius: 15), paint: .secondary, isDetail: true),
      Shape(path: line(600, 264), paint: .secondary, isDetail: true),
      Shape(path: line(664, 180), paint: .secondary, isDetail: true),
    ]
  }

  /// Catalog: four tiles of a design system.
  static func tiles() -> [Shape] {
    let side: CGFloat = 236
    let gap: CGFloat = 44
    let origin = (1024 - side * 2 - gap) / 2
    func tile(_ column: CGFloat, _ row: CGFloat) -> CGPath {
      Draw.roundedRect(CGRect(x: origin + column * (side + gap), y: origin + row * (side + gap), width: side, height: side), radius: 60)
    }
    return [
      Shape(path: tile(0, 0), paint: .ink),
      Shape(path: tile(1, 0), paint: .accent(light: "amber-400", dark: "amber-300", gray: 0.8)),
      Shape(path: tile(0, 1), paint: .accent(light: "green-500", dark: "green-400", gray: 0.65)),
      Shape(path: tile(1, 1), paint: .secondary),
    ]
  }
}

enum Layout {
  static let canvas: CGFloat = 1024
  /// The square the mark is fitted into, so every app's mark carries the same visual weight.
  static let box: CGFloat = 600
  /// The mark sits a little above centre, where the eye expects it.
  static let opticalLift: CGFloat = 8
  /// Apple's macOS icon template: an 824-unit body on a 1024-unit canvas, its corners a continuous curve, with a soft shadow below.
  static let macBody: CGFloat = 824.0 / 1024
  static let macExponent: CGFloat = 5

  static func fitted(_ shapes: [Shape], weight: CGFloat) -> [Shape] {
    let bounds = shapes.filter { if case .glow = $0.paint { false } else { true } }.map(\.path.boundingBoxOfPath).reduce(CGRect.null) { $0.union($1) }
    let scale = box * weight / max(bounds.width, bounds.height)
    let transform = CGAffineTransform(translationX: canvas / 2, y: canvas / 2 - opticalLift).scaledBy(x: scale, y: scale)
      .translatedBy(x: -bounds.midX, y: -bounds.midY)
    return shapes.map { Shape(path: Draw.transformed($0.path, transform), paint: $0.paint) }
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
    let body: CGRect
    switch variant {
    case .light:
      body = canvas
      try background(of: icon, in: body, clip: nil, context: context)
    case .dark, .tinted:
      body = canvas
    case .mac:
      let inset = size * (1 - Layout.macBody) / 2
      body = canvas.insetBy(dx: inset, dy: inset)
      let shape = Layout.squircle(in: body)
      context.saveGState()
      context.setShadow(offset: CGSize(width: 0, height: -size * 10 / 1024), blur: size * 20 / 1024, color: CGColor(gray: 0, alpha: 0.3))
      context.addPath(shape)
      context.setFillColor(try tokens.color(Brand.backgroundBottom))
      context.fillPath()
      context.restoreGState()
      try background(of: icon, in: body, clip: shape, context: context)
    }

    context.saveGState()
    context.translateBy(x: body.minX, y: body.maxY)
    context.scaleBy(x: body.width / Layout.canvas, y: -body.width / Layout.canvas)
    try mark(of: icon, variant: variant, unit: body.width / Layout.canvas, simplified: side <= Brand.smallestDetailedSide, context: context)
    context.restoreGState()

    let data = NSMutableData()
    guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
      throw .renderFailed(app: icon.app)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw .renderFailed(app: icon.app) }
    return data as Data
  }

  private func background(of icon: AppIcon, in rect: CGRect, clip: CGPath?, context: CGContext) throws(IconError) {
    context.saveGState()
    if let clip {
      context.addPath(clip)
      context.clip()
    }
    try linear([Brand.backgroundTop, Brand.backgroundBottom], from: CGPoint(x: rect.midX, y: rect.maxY), to: CGPoint(x: rect.midX, y: rect.minY), in: context)
    let sheen = [CGColor(gray: 1, alpha: 0.16), CGColor(gray: 1, alpha: 0)] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: sheen, locations: [0, 1]) {
      let center = CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.1)
      context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: rect.width * 0.75, options: [])
    }
    context.restoreGState()
  }

  private func mark(of icon: AppIcon, variant: Variant, unit: CGFloat, simplified: Bool, context: CGContext) throws(IconError) {
    let shapes = Layout.fitted(icon.shapes, weight: icon.weight).filter { !(simplified && $0.isDetail) }
    let solid = shapes.filter { if case .glow = $0.paint { false } else { true } }
    if variant == .light || variant == .mac {
      let silhouette = solid.map(\.path).reduce(CGMutablePath() as CGPath) { $0.union($1) }
      context.saveGState()
      context.setShadow(offset: CGSize(width: 0, height: -18 * unit), blur: 36 * unit, color: try tokens.color("indigo-950", alpha: 0.45))
      context.addPath(silhouette)
      context.setFillColor(try tokens.color(Brand.backgroundBottom))
      context.fillPath()
      context.restoreGState()
    }
    let silhouetteBounds = solid.map(\.path.boundingBoxOfPath).reduce(CGRect.null) { $0.union($1) }
    for shape in shapes {
      context.saveGState()
      context.addPath(shape.path)
      switch (shape.paint, variant) {
      case (.ink, .tinted):
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fillPath()
      case (.ink, .dark):
        context.clip()
        try linear([icon.palette.darkInkTop, icon.palette.darkInkBottom], over: silhouetteBounds, in: context)
      case (.ink, _):
        context.clip()
        try linear([icon.palette.inkTop, icon.palette.inkBottom], over: silhouetteBounds, in: context)
      case (.secondary, .tinted):
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fillPath()
      case (.secondary, .dark):
        context.setFillColor(try tokens.color(icon.palette.darkSecondary))
        context.fillPath()
      case (.secondary, _):
        context.setFillColor(try tokens.color(icon.palette.secondary))
        context.fillPath()
      case (.accent(_, _, let gray), .tinted):
        context.setFillColor(CGColor(gray: gray, alpha: 1))
        context.fillPath()
      case (.accent(_, let dark, _), .dark):
        context.setFillColor(try tokens.color(dark))
        context.fillPath()
      case (.accent(let light, _, _), _):
        context.setFillColor(try tokens.color(light))
        context.fillPath()
      case (.glow(let light, let dark), _):
        context.beginPath()
        let bounds = shape.path.boundingBoxOfPath
        let base = variant == .tinted ? CGColor(gray: 1, alpha: 0.35) : try tokens.color(variant == .dark ? dark : light, alpha: 0.55)
        let colors = [base, base.copy(alpha: 0) ?? base] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
          context.drawRadialGradient(
            gradient, startCenter: CGPoint(x: bounds.midX, y: bounds.midY), startRadius: 0, endCenter: CGPoint(x: bounds.midX, y: bounds.midY),
            endRadius: bounds.width / 2, options: [])
        }
      }
      context.restoreGState()
    }
  }

  private func linear(_ names: [String], over rect: CGRect, in context: CGContext) throws(IconError) {
    try linear(names, from: CGPoint(x: rect.midX, y: rect.minY), to: CGPoint(x: rect.midX, y: rect.maxY), in: context)
  }

  private func linear(_ names: [String], from start: CGPoint, to end: CGPoint, in context: CGContext) throws(IconError) {
    var colors: [CGColor] = []
    for name in names { colors.append(try tokens.color(name)) }
    guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil) else {
      throw .renderFailed(app: names.joined(separator: ","))
    }
    context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  }
}

enum AssetCatalog {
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

  /// The welcome screen's copy of the icon (`ShadowWelcome`), up to twice its 88-point side at the largest text size.
  static let markPoints = 176
  static let markScales = [1, 2, 3]

  static var markSet: String {
    let entries = markScales.map { scale in
      "    {\n      \"filename\" : \"AppMark@\(scale)x.png\",\n      \"idiom\" : \"universal\",\n      \"scale\" : \"\(scale)x\"\n    }"
    }
    return "{\n  \"images\" : [\n\(entries.joined(separator: ",\n"))\n  ],\n\(info)\n}\n"
  }
}

let icons = [
  AppIcon(
    app: "Accrue",
    palette: Palette(
      inkTop: "neutral-white", inkBottom: "indigo-100", secondary: "indigo-300",
      darkInkTop: "indigo-100", darkInkBottom: "indigo-300", darkSecondary: "indigo-500"),
    shapes: Marks.coins()),
  AppIcon(
    app: "Reader",
    palette: Palette(
      inkTop: "reader-paper-surface", inkBottom: "reader-paper-rule", secondary: "indigo-300",
      darkInkTop: "reader-paper-surface", darkInkBottom: "reader-paper-rule", darkSecondary: "indigo-500"),
    shapes: Marks.shelf()),
  AppIcon(
    app: "NovelForge",
    palette: Palette(
      inkTop: "neutral-white", inkBottom: "indigo-100", secondary: "indigo-300",
      darkInkTop: "indigo-100", darkInkBottom: "indigo-300", darkSecondary: "indigo-500"),
    shapes: Marks.quill(), weight: 1.04),
  AppIcon(
    app: "Folio",
    palette: Palette(
      inkTop: "neutral-white", inkBottom: "indigo-100", secondary: "indigo-300",
      darkInkTop: "indigo-100", darkInkBottom: "indigo-300", darkSecondary: "indigo-500"),
    shapes: Marks.sheets()),
  AppIcon(
    app: "Catalog",
    palette: Palette(
      inkTop: "neutral-white", inkBottom: "indigo-100", secondary: "indigo-300",
      darkInkTop: "indigo-100", darkInkBottom: "indigo-300", darkSecondary: "indigo-500"),
    shapes: Marks.tiles(), hasWelcome: false),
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
  let renderer = Renderer(tokens: try ColorTokens(contentsOf: root.appending(path: "Tuist/.build/checkouts/shadow-kit/Design/tokens.json")))
  for icon in icons {
    let catalog = root.appending(path: "Apps/\(icon.app)/Resources/Assets.xcassets")
    let set = catalog.appending(path: "AppIcon.appiconset")
    try clearImages(in: set)
    try write(Data(AssetCatalog.root.utf8), to: catalog.appending(path: "Contents.json"))
    try write(Data(AssetCatalog.appIconSet.utf8), to: set.appending(path: "Contents.json"))
    try write(try renderer.png(of: icon, variant: .light, side: 1024), to: set.appending(path: "AppIcon-1024.png"))
    try write(try renderer.png(of: icon, variant: .dark, side: 1024), to: set.appending(path: "AppIcon-dark-1024.png"))
    try write(try renderer.png(of: icon, variant: .tinted, side: 1024), to: set.appending(path: "AppIcon-tinted-1024.png"))
    for side in AssetCatalog.macPixelSizes {
      try write(try renderer.png(of: icon, variant: .mac, side: side), to: set.appending(path: "AppIcon-mac-\(side).png"))
    }
    if icon.hasWelcome {
      let mark = catalog.appending(path: "AppMark.imageset")
      try clearImages(in: mark)
      try write(Data(AssetCatalog.markSet.utf8), to: mark.appending(path: "Contents.json"))
      for scale in AssetCatalog.markScales {
        try write(try renderer.png(of: icon, variant: .light, side: AssetCatalog.markPoints * scale), to: mark.appending(path: "AppMark@\(scale)x.png"))
      }
    }
    print("Wrote \(set.path)")
  }
} catch {
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(1)
}
