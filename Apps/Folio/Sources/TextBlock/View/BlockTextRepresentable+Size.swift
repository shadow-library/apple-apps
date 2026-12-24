import SwiftUI

extension BlockTextRepresentable {
  /// A text takes the width it is offered and the height its words need there. Asked for its smallest or largest size it answers without laying anything out.
  func size(for proposal: ProposedViewSize, now width: CGFloat, _ height: (CGFloat) -> CGFloat) -> CGSize {
    let wanted = proposal.width ?? (width > 0 ? width : Self.idealWidth)
    guard wanted > 0, wanted.isFinite else { return CGSize(width: max(wanted, 0), height: ceil(input.theme.size * 1.3)) }
    return CGSize(width: wanted, height: height(wanted))
  }

  private static let idealWidth: CGFloat = 320
}
