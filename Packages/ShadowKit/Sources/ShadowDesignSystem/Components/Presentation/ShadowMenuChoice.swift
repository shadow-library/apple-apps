import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// One choice inside a `Menu`. On iOS 27 SwiftUI drops the accessibility identifier of a `Toggle` or a `Picker` option in a menu and keeps a button's, so
/// a choice is a button showing a checkmark while it is chosen. A menu lines up only the titles of items that have an image, so an unchosen choice shows a
/// transparent one.
public struct ShadowMenuChoice<Title: View>: View {
  private let isSelected: Bool
  private let identifier: String
  private let action: () -> Void
  private let title: Title

  public init(isSelected: Bool, identifier: String, action: @escaping () -> Void, @ViewBuilder title: () -> Title) {
    self.isSelected = isSelected
    self.identifier = identifier
    self.action = action
    self.title = title()
  }

  public var body: some View {
    Button(action: action) {
      Label {
        title
      } icon: {
        isSelected ? Image(systemName: "checkmark") : Self.blank
      }
      // Built with the SDK of macOS 27, a menu hides the image of an item that does not ask for it.
      .labelStyle(.titleAndIcon)
    }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(identifier)
  }

  private static var blank: Image {
    #if canImport(UIKit)
      Image(uiImage: (UIImage(systemName: "checkmark") ?? UIImage()).withTintColor(.clear, renderingMode: .alwaysOriginal))
    #else
      Image(nsImage: NSImage(size: NSSize(width: 13, height: 13), flipped: false) { _ in true })
    #endif
  }
}
