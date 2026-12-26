import ShadowDesignSystem
import Synchronization

#if canImport(UIKit)
  import UIKit

  typealias PlatformFont = UIFont
  typealias PlatformColor = UIColor
  typealias PlatformImage = UIImage
  typealias PlatformView = UIView
  typealias TextDrawingOptions = NSStringDrawingOptions
#else
  import AppKit

  typealias PlatformFont = NSFont
  typealias PlatformColor = NSColor
  typealias PlatformImage = NSImage
  typealias PlatformView = NSView
  typealias TextDrawingOptions = NSString.DrawingOptions
#endif

nonisolated enum ReaderFonts {
  private struct Key: Hashable {
    let typeface: ReaderTypeface
    let size: Double
    let bold: Bool
    let italic: Bool
  }

  // Fonts are immutable and safe to share across threads; AppKit just does not mark them Sendable.
  private struct Shared: @unchecked Sendable {
    let font: PlatformFont
  }

  private static let cache = Mutex<[Key: Shared]>([:])

  static func font(_ typeface: ReaderTypeface, size: Double, bold: Bool = false, italic: Bool = false) -> PlatformFont {
    let key = Key(typeface: typeface, size: (size * 4).rounded() / 4, bold: bold, italic: italic)
    if let shared = cache.withLock({ $0[key] }) { return shared.font }
    let shared = Shared(font: make(typeface, size: key.size, bold: bold, italic: italic))
    cache.withLock { $0[key] = shared }
    return shared.font
  }

  private static func make(_ typeface: ReaderTypeface, size: Double, bold: Bool, italic: Bool) -> PlatformFont {
    let size = CGFloat(size)
    let weight: PlatformFont.Weight = bold ? .semibold : .regular
    let base: PlatformFont =
      typeface == .mono ? .monospacedSystemFont(ofSize: size, weight: weight) : designed(.systemFont(ofSize: size, weight: weight), typeface: typeface, size: size)
    guard italic else { return base }
    return typeface == .rounded ? slanted(base, size: size) : italicized(base, size: size)
  }

  /// The system's rounded design has no italic face.
  private static func slanted(_ font: PlatformFont, size: CGFloat) -> PlatformFont {
    let slope: CGFloat = 0.2
    #if canImport(UIKit)
      return UIFont(descriptor: font.fontDescriptor.withMatrix(CGAffineTransform(a: 1, b: 0, c: slope, d: 1, tx: 0, ty: 0)), size: size)
    #else
      return NSFont(descriptor: font.fontDescriptor.withMatrix(AffineTransform(m11: 1, m12: 0, m21: slope, m22: 1, tX: 0, tY: 0)), size: size) ?? font
    #endif
  }

  /// The Mac’s body style is a control size, so it reads at a fixed size instead of Dynamic Type.
  static func baseSize(dynamicBody: Double) -> Double {
    #if os(macOS)
      16
    #else
      dynamicBody
    #endif
  }

  #if canImport(UIKit)
    private static func designed(_ font: UIFont, typeface: ReaderTypeface, size: CGFloat) -> UIFont {
      guard let design = design(typeface), let descriptor = font.fontDescriptor.withDesign(design) else { return font }
      return UIFont(descriptor: descriptor, size: size)
    }

    private static func italicized(_ font: UIFont, size: CGFloat) -> UIFont {
      guard let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) else { return font }
      return UIFont(descriptor: descriptor, size: size)
    }

    private static func design(_ typeface: ReaderTypeface) -> UIFontDescriptor.SystemDesign? {
      switch typeface {
      case .serif: .serif
      case .rounded: .rounded
      case .sans, .mono: nil
      }
    }
  #else
    private static func designed(_ font: NSFont, typeface: ReaderTypeface, size: CGFloat) -> NSFont {
      guard let design = design(typeface), let descriptor = font.fontDescriptor.withDesign(design) else { return font }
      return NSFont(descriptor: descriptor, size: size) ?? font
    }

    private static func italicized(_ font: NSFont, size: CGFloat) -> NSFont {
      let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
      return NSFont(descriptor: descriptor, size: size) ?? font
    }

    private static func design(_ typeface: ReaderTypeface) -> NSFontDescriptor.SystemDesign? {
      switch typeface {
      case .serif: .serif
      case .rounded: .rounded
      case .sans, .mono: nil
      }
    }
  #endif
}

extension PlatformColor {
  nonisolated convenience init(_ rgba: ShadowRGBA) {
    #if canImport(UIKit)
      self.init(red: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha)
    #else
      self.init(srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha)
    #endif
  }
}

nonisolated enum ChapterImages {
  static func image(from data: Data) -> PlatformImage? {
    PlatformImage(data: data)
  }
}

@MainActor
enum ReaderBackgroundWork {
  static func run(_ work: @escaping @MainActor () async -> Void) {
    #if canImport(UIKit)
      let assertion = BackgroundAssertion()
      Task {
        await work()
        assertion.end()
      }
    #else
      Task { await work() }
    #endif
  }
}

#if canImport(UIKit)
  @MainActor
  private final class BackgroundAssertion {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    init() {
      identifier = UIApplication.shared.beginBackgroundTask(withName: "com.shadow.apps.reader.reader.save-place") { [weak self] in
        MainActor.assumeIsolated { self?.end() }
      }
    }

    func end() {
      guard identifier != .invalid else { return }
      UIApplication.shared.endBackgroundTask(identifier)
      identifier = .invalid
    }
  }
#endif
