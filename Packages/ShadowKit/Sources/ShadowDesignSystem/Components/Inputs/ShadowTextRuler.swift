import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// SwiftUI's `Text` leaves out the font's leading, which a text view draws, so a `Text` measures long notes too short.
nonisolated struct ShadowTextRuler: Hashable, Sendable {
  let dynamicTypeSize: DynamicTypeSize
  let legibilityWeight: LegibilityWeight?
  let lineSpacing: CGFloat

  func height(of text: String, width: CGFloat) -> CGFloat {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = lineSpacing
    let string = NSAttributedString(string: text, attributes: [.font: bodyFont, .paragraphStyle: style])
    return string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height.rounded(.up)
  }

  #if os(macOS)
    private var bodyFont: NSFont { .preferredFont(forTextStyle: .body) }
  #else
    private var bodyFont: UIFont {
      let traits = UITraitCollection {
        $0.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
        $0.legibilityWeight = legibilityWeight == .bold ? .bold : .regular
      }
      return .preferredFont(forTextStyle: .body, compatibleWith: traits)
    }
  #endif
}

nonisolated struct ShadowTextEditorLayout: Layout {
  let text: String
  let ruler: ShadowTextRuler
  let insets: CGSize
  let minHeight: CGFloat
  let maxHeight: CGFloat?

  func makeCache(subviews: Subviews) -> [CGFloat: CGFloat] { [:] }

  func updateCache(_ cache: inout [CGFloat: CGFloat], subviews: Subviews) { cache = [:] }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGFloat: CGFloat]) -> CGSize {
    let width = proposal.replacingUnspecifiedDimensions().width
    let content = cache[width] ?? contentHeight(width: width, placeholder: subviews.dropFirst().first)
    cache[width] = content
    return CGSize(width: width, height: height(fitting: content, proposed: proposal.height))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGFloat: CGFloat]) {
    for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
  }

  func height(fitting content: CGFloat, proposed: CGFloat?) -> CGFloat {
    guard let maxHeight else { return max(content, minHeight) }
    return max(min(content, maxHeight, proposed ?? .infinity), minHeight)
  }

  private func contentHeight(width: CGFloat, placeholder: LayoutSubview?) -> CGFloat {
    let spareLine = "\n"
    let written = ruler.height(of: text + spareLine, width: max(width - 2 * insets.width, 1)) + 2 * insets.height
    guard let placeholder else { return written }
    return max(written, placeholder.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
  }
}
