import SwiftUI

nonisolated enum ProseDirection {
  private static let rightToLeft: [ClosedRange<UInt32>] = [0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF]

  /// The direction of the first letter, as the text system lays a paragraph out; nil when there is no letter.
  static func natural(of text: String) -> LayoutDirection? {
    guard let letter = text.unicodeScalars.first(where: \.properties.isAlphabetic) else { return nil }
    return rightToLeft.contains { $0.contains(letter.value) } ? .rightToLeft : .leftToRight
  }
}

extension View {
  /// Lines the text up on the side its own script starts from, whatever the interface's language.
  func proseDirection(of text: String) -> some View {
    modifier(ProseDirectionModifier(direction: ProseDirection.natural(of: text)))
  }
}

private struct ProseDirectionModifier: ViewModifier {
  let direction: LayoutDirection?
  @Environment(\.layoutDirection) private var inherited

  func body(content: Content) -> some View {
    content.frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, direction ?? inherited)
  }
}
