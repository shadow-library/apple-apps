import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Over selected words where a pointer can reach it.
struct FloatingFormatBar: View {
  let controller: BlockTextController

  var body: some View {
    HStack(spacing: Spacing.space05) {
      if controller.isLine {
        TurnIntoMenu(controller: controller, place: .floating)
        Divider().frame(height: Spacing.space5)
      }
      MarkButtons(controller: controller, place: .floating)
      Divider().frame(height: Spacing.space5)
      TextColorMenu(controller: controller, place: .floating)
      LinkButton(controller: controller, place: .floating)
      ClearFormattingButton(controller: controller, place: .floating)
    }
    .padding(Spacing.space1)
    .fixedSize()
    .shadowGlass(in: RoundedRectangle(cornerRadius: BarShape.radius, style: .continuous))
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Format", tableName: "TextBlock"))
  }
}

/// Beside a link or a mention: where it goes, and what can be done with it.
struct LinkBar: View {
  let item: InlineItem
  let controller: BlockTextController
  let maximumWidth: CGFloat

  var body: some View {
    let actions = LinkAction.offered(for: item, by: controller)
    HStack(spacing: Spacing.space05) {
      AtMost(width: max(min(Self.addressWidth, maximumWidth - CGFloat(actions.count) * (IconButton.side + Spacing.space05) - Spacing.space2), Spacing.space10)) {
        Text(verbatim: address)
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .lineLimit(1)
          .truncationMode(.middle)
          .padding(.horizontal, Spacing.space2)
          .accessibilityIdentifier(TextBlockAccessibilityID.linkAddress)
      }
      ForEach(actions, id: \.self) { action in
        FormatButton(title: Text(action.title(for: item.target)), systemImage: action.systemImage, identifier: TextBlockAccessibilityID.Bar.link.id(action.rawValue)) {
          controller.perform(action, on: item)
        }
      }
    }
    .padding(Spacing.space1)
    .fixedSize()
    .shadowGlass(in: RoundedRectangle(cornerRadius: BarShape.radius, style: .continuous))
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Link", tableName: "TextBlock"))
  }

  private var address: String { if case .url(let address) = item.target { address } else { controller.title(of: item) } }

  private static let addressWidth: CGFloat = 220
}

/// As wide as its content likes to be, up to a limit, however much room there is.
private struct AtMost: Layout {
  let width: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let content = subviews.first else { return .zero }
    let natural = content.sizeThatFits(.unspecified)
    return natural.width <= width ? natural : content.sizeThatFits(ProposedViewSize(width: width, height: nil))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}

enum BarShape {
  static var radius: CGFloat { ShadowDensity.current == .touch ? Radius.panel : Radius.xl }
}

/// Everything that floats beside the text of a block, one thing at a time.
struct CaretPanelContent: View {
  let controller: BlockTextController
  let room: CaretPanelRoom

  var body: some View {
    Group {
      if let menu = controller.menu, !menu.isEmpty {
        CaretMenuView(menu: menu, maximumHeight: min(room.size.height, Self.menuHeight)) { controller.choose($0) }
      } else if let bar = controller.bar, controller.menu == nil {
        switch bar {
        case .format: FloatingFormatBar(controller: controller)
        case .link(let item): LinkBar(item: item, controller: controller, maximumWidth: room.size.width)
        }
      }
    }
    .onGeometryChange(for: CGSize.self) {
      $0.size
    } action: {
      room.measured($0)
    }
    .shadowTheme()
  }

  static let menuHeight: CGFloat = 320
}

/// How much room the panel's place leaves, and how much its content takes.
@MainActor
@Observable
final class CaretPanelRoom {
  var size = CGSize(width: CaretMenuView.width, height: CaretPanelContent.menuHeight)
  @ObservationIgnored var measured: (CGSize) -> Void = { _ in }
}
