import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// One choice inside a `Menu`. On iOS 27 SwiftUI drops the accessibility identifier of a `Toggle` or a `Picker` option in a menu and keeps a button's, so
/// a choice is a button showing a checkmark while it is chosen. A menu lines up only the titles of items that have an image, so an unchosen choice shows a
/// transparent one.
struct MenuChoice<Title: View>: View {
  let isSelected: Bool
  let identifier: String
  let action: () -> Void
  @ViewBuilder let title: () -> Title

  var body: some View {
    Button(action: action) {
      Label {
        title()
      } icon: {
        isSelected ? Image(systemName: "checkmark") : Self.blank
      }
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
