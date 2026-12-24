import FolioCore
import ShadowDesignSystem
import SwiftUI

/// An entry of a block's menu. SwiftUI shows it from a secondary click, UIKit from a handle that is held, so both are made from this.
struct BlockMenuItem: Identifiable {
  enum Action {
    case run(() -> Void)
    case menu([BlockMenuSection])
  }

  let id: String
  let title: String
  var systemImage: String?
  /// Nil for an entry that is no choice.
  var isOn: Bool?
  var isDestructive = false
  var isEnabled = true
  let action: Action

  init(
    _ id: String, _ title: String, systemImage: String? = nil, isOn: Bool? = nil, isDestructive: Bool = false, isEnabled: Bool = true, run: @escaping () -> Void
  ) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.isOn = isOn
    self.isDestructive = isDestructive
    self.isEnabled = isEnabled
    action = .run(run)
  }

  init(_ id: String, _ title: String, systemImage: String? = nil, menu: [BlockMenuSection]) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    action = .menu(menu.filter { !$0.items.isEmpty })
  }
}

struct BlockMenuSection: Identifiable {
  let id: String
  var title: String?
  let items: [BlockMenuItem]
}

struct BlockMenuSections: View {
  let sections: [BlockMenuSection]

  var body: some View {
    ForEach(sections.filter { !$0.items.isEmpty }) { section in
      if let title = section.title {
        Section(title) { ForEach(section.items) { BlockMenuEntry(item: $0) } }
      } else {
        Section { ForEach(section.items) { BlockMenuEntry(item: $0) } }
      }
    }
  }
}

private struct BlockMenuEntry: View {
  let item: BlockMenuItem

  var body: some View {
    switch item.action {
    case .run(let run):
      if let isOn = item.isOn {
        ShadowMenuChoice(isSelected: isOn, identifier: BlocksAccessibilityID.menu(item.id), action: run) { Text(verbatim: item.title) }.disabled(!item.isEnabled)
      } else {
        Button(role: item.isDestructive ? .destructive : nil, action: run) { label }
          .disabled(!item.isEnabled)
          .accessibilityIdentifier(BlocksAccessibilityID.menu(item.id))
      }
    case .menu(let sections):
      Menu {
        BlockMenuSections(sections: sections)
      } label: {
        label
      }
      .accessibilityIdentifier(BlocksAccessibilityID.menu(item.id))
    }
  }

  @ViewBuilder
  private var label: some View {
    if let systemImage = item.systemImage { Label(item.title, systemImage: systemImage) } else { Text(verbatim: item.title) }
  }
}

/// A block's menu in a view: made only when it is opened.
struct BlockMenuContent: View {
  let context: BlockContext
  let id: BlockID

  var body: some View { BlockMenuSections(sections: BlockMenu(context: context, id: id).sections) }
}

#if canImport(UIKit)
  import UIKit

  extension [BlockMenuSection] {
    var uiMenu: UIMenu { UIMenu(children: filter { !$0.items.isEmpty }.map(\.uiMenu)) }
  }

  extension BlockMenuSection {
    fileprivate var uiMenu: UIMenu { UIMenu(title: title ?? "", options: .displayInline, children: items.map(\.uiElement)) }
  }

  extension BlockMenuItem {
    fileprivate var uiElement: UIMenuElement {
      let image = systemImage.flatMap { UIImage(systemName: $0) }
      switch action {
      case .run(let run):
        var attributes = UIMenuElement.Attributes()
        if isDestructive { attributes.insert(.destructive) }
        if !isEnabled { attributes.insert(.disabled) }
        return UIAction(
          title: title, image: image, identifier: UIAction.Identifier(BlocksAccessibilityID.menu(id)), attributes: attributes, state: isOn == true ? .on : .off
        ) { _ in run() }
      case .menu(let sections): return UIMenu(title: title, image: image, children: sections.map(\.uiMenu))
      }
    }
  }
#endif
