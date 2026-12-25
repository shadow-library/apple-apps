#if canImport(UIKit)
  import FolioCore
  import Observation
  import ShadowDesignSystem
  import SwiftUI
  import UIKit

  /// The bar above the keyboard. All texts of a window share one, so that it stays where it is while the caret goes from block to block.
  @MainActor
  @Observable
  final class TouchFormatBar {
    weak var controller: BlockTextController?
    @ObservationIgnored private var accessory: Accessory?

    private static let bars = NSMapTable<UIWindow, TouchFormatBar>.weakToStrongObjects()

    static func of(_ surface: any BlockTextSurface) -> TouchFormatBar? {
      guard let window = (surface as? UIView)?.window else { return nil }
      if let bar = bars.object(forKey: window) { return bar }
      let bar = TouchFormatBar()
      bars.setObject(bar, forKey: window)
      return bar
    }

    var view: UIView {
      if let accessory { return accessory }
      let made = Accessory(self)
      accessory = made
      return made
    }

    /// The keyboard asks a plain view for its height and gives it the width.
    private final class Accessory: UIView {
      private let host: UIHostingController<AnyView>

      init(_ bar: TouchFormatBar) {
        host = UIHostingController(rootView: AnyView(TouchFormatBarContent(bar: bar).shadowTheme()))
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: TouchFormatBarContent.height))
        autoresizingMask = .flexibleWidth
        backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.frame = bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(host.view)
      }

      @available(*, unavailable)
      required init?(coder: NSCoder) { nil }

      override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: TouchFormatBarContent.height) }
    }
  }

  private struct TouchFormatBarContent: View {
    let bar: TouchFormatBar

    static let height = ShadowMetrics.tapTarget + Spacing.space3 * 2

    var body: some View {
      HStack(spacing: Spacing.space2) {
        if let controller = bar.controller {
          ScrollView(.horizontal) {
            HStack(spacing: Spacing.space05) { TouchFormatButtons(controller: controller) }.padding(.horizontal, Spacing.space2)
          }
          .scrollIndicators(.hidden)
          .clipShape(Capsule())
          .shadowGlass(.regular.interactive())
          FormatButton(
            title: Text("Hide Keyboard", tableName: "TextBlock"), systemImage: "keyboard.chevron.compact.down", identifier: TextBlockAccessibilityID.Bar.touch.id("hide-keyboard")
          ) {
            controller.surface?.dropKeyboard()
          }
          .shadowGlass(.regular.interactive())
        }
      }
      .padding(.horizontal, Spacing.space3)
      .padding(.vertical, Spacing.space3)
      .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
  }

  private struct TouchFormatButtons: View {
    let controller: BlockTextController

    var body: some View {
      if controller.isLine {
        FormatButton(
          title: Text("Add Block", tableName: "TextBlock"), systemImage: "plus", identifier: TextBlockAccessibilityID.Bar.touch.id("add-block"),
          isOn: controller.menu?.kind == .command
        ) {
          controller.openBlockMenu()
        }
      }
      if controller.isLine || controller.isCode { TurnIntoMenu(controller: controller, place: .touch) }
      if !controller.isCode {
        divider
        MarkButtons(controller: controller, place: .touch)
        TextColorMenu(controller: controller, place: .touch)
        LinkButton(controller: controller, place: .touch)
        ClearFormattingButton(controller: controller, place: .touch)
      }
      if controller.isLine || controller.isCode {
        divider
        ForEach(BlockMove.allCases) { move in
          FormatButton(
            title: Text(move.title), systemImage: move.systemImage, identifier: TextBlockAccessibilityID.Bar.touch.id(move.rawValue),
            isEnabled: controller.input.commands?.canPerform(move.command) != false
          ) {
            controller.run(move.command)
          }
        }
      }
      if let undo = controller.input.undo {
        divider
        FormatButton(
          title: Text("Undo", tableName: "TextBlock"), systemImage: "arrow.uturn.backward", identifier: TextBlockAccessibilityID.Bar.touch.id("undo"), isEnabled: undo.canUndo(),
          action: undo.undo)
        FormatButton(
          title: Text("Redo", tableName: "TextBlock"), systemImage: "arrow.uturn.forward", identifier: TextBlockAccessibilityID.Bar.touch.id("redo"), isEnabled: undo.canRedo(),
          action: undo.redo)
      }
    }

    private var divider: some View { Divider().frame(height: Spacing.space6).padding(.horizontal, Spacing.space1) }
  }

  /// Where a block goes without dragging it.
  private nonisolated enum BlockMove: String, CaseIterable, Identifiable {
    case outdent, indent
    case up = "move-up"
    case down = "move-down"

    var id: Self { self }

    var command: EditorCommand {
      switch self {
      case .outdent: .outdent
      case .indent: .indent
      case .up: .moveUp
      case .down: .moveDown
      }
    }

    var title: LocalizedStringResource {
      switch self {
      case .outdent: LocalizedStringResource("Outdent", table: "TextBlock")
      case .indent: LocalizedStringResource("Indent", table: "TextBlock")
      case .up: LocalizedStringResource("Move Up", table: "TextBlock")
      case .down: LocalizedStringResource("Move Down", table: "TextBlock")
      }
    }

    var systemImage: String {
      switch self {
      case .outdent: "decrease.indent"
      case .indent: "increase.indent"
      case .up: "arrow.up"
      case .down: "arrow.down"
      }
    }
  }
#endif
