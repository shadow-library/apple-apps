import SwiftUI

#if os(iOS)
  import UIKit
#endif

extension View {
  /// Gives a bare tab bar item its tab's accessibility identifier, in tab order, once the bar holds one item per identifier. In about one launch in five on
  /// iOS 27 SwiftUI never hands a `Tab`'s `.accessibilityIdentifier` to its tab bar button and never retries (F-launch-tab-ids), nor to a tab re-inserted at
  /// runtime. Put it on every tab's content.
  public func tabBarIdentifiers(_ identifiers: [String]) -> some View {
    #if os(iOS)
      background(TabBarIdentifierProbe(identifiers: identifiers).frame(width: 0, height: 0).accessibilityHidden(true))
    #else
      self
    #endif
  }
}

#if os(iOS)
  private struct TabBarIdentifierProbe: UIViewControllerRepresentable {
    let identifiers: [String]

    func makeUIViewController(context: Context) -> ProbeController { ProbeController() }

    func updateUIViewController(_ controller: ProbeController, context: Context) {
      controller.identifiers = identifiers
      controller.apply()
    }
  }

  private final class ProbeController: UIViewController {
    var identifiers: [String] = []

    override func loadView() {
      view = UIView()
      view.isUserInteractionEnabled = false
      view.isAccessibilityElement = false
    }

    override func didMove(toParent parent: UIViewController?) {
      super.didMove(toParent: parent)
      apply()
    }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      apply()
    }

    func apply() {
      guard let items = tabBarController?.tabBar.items, items.count == identifiers.count else { return }
      for (item, identifier) in zip(items, identifiers) where item.accessibilityIdentifier?.isEmpty ?? true { item.accessibilityIdentifier = identifier }
    }
  }
#endif
