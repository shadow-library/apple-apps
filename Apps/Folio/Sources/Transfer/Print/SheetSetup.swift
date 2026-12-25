import CoreGraphics
import Foundation

/// The paper and how much of it is written on, in points.
nonisolated struct SheetSetup: Hashable, Sendable {
  enum Paper: String, CaseIterable, Sendable {
    case a4, letter

    /// The sizes stand.
    var size: CGSize {
      switch self {
      case .a4: CGSize(width: 595.28, height: 841.89)
      case .letter: CGSize(width: 612, height: 792)
      }
    }

    static func usual(in locale: Locale) -> Paper {
      let letter: Set<String> = ["US", "CA", "MX", "PH", "CL", "CO", "VE", "GT", "CR", "SV", "NI", "PA", "PR", "DO", "BZ", "BO"]
      return locale.region.map { letter.contains($0.identifier) } == true ? .letter : .a4
    }
  }

  enum Margins: String, CaseIterable, Sendable {
    case narrow, normal, wide

    var points: CGFloat {
      switch self {
      case .narrow: 36
      case .normal: 57
      case .wide: 85
      }
    }
  }

  var paper = Paper.a4
  var isLandscape = false
  var margins = Margins.normal

  var size: CGSize { isLandscape ? CGSize(width: paper.size.height, height: paper.size.width) : paper.size }

  /// Where the words go. Below it is always room for the page number.
  var content: CGRect {
    let side = margins.points
    let bottom = max(side, Self.footer)
    return CGRect(x: side, y: side, width: size.width - side * 2, height: size.height - side - bottom)
  }

  /// Where a reader that is led to a place has the top of its window, counted from the foot of the paper. A little of what is above stays in sight.
  func top(of y: CGFloat) -> CGFloat { min(size.height - content.minY - y + 8, size.height) }

  private static let footer: CGFloat = 46
}
