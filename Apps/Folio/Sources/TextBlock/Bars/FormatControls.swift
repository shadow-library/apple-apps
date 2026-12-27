import FolioCore
import ShadowDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// A button of a format bar. The words are for VoiceOver and the pointer.
struct FormatButton: View {
  let title: Text
  let systemImage: String
  let identifier: String
  var isOn = false
  var isEnabled = true
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
      .labelStyle(.iconOnly)
    }
    .buttonStyle(FormatButtonStyle(isOn: isOn))
    .disabled(!isEnabled)
    .help(title)
    .accessibilityAddTraits(isOn ? .isSelected : [])
    .accessibilityIdentifier(identifier)
  }
}

struct FormatButtonStyle: ButtonStyle {
  var isOn = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(!isEnabled ? ShadowColor.textTertiary : isOn ? ShadowColor.accentText : ShadowColor.textPrimary)
      .frame(minWidth: IconButton.side, minHeight: IconButton.side)
      .background(isOn ? ShadowColor.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.5 : 1)
  }
}

struct MarkButtons: View {
  let controller: BlockTextController
  let place: TextBlockAccessibilityID.Bar

  var body: some View {
    let marks = controller.selectionStyle.marks
    ForEach(FormatMark.allCases) { mark in
      FormatButton(title: Text(mark.title), systemImage: mark.systemImage, identifier: place.id(mark.rawValue), isOn: marks.contains(mark.marks)) {
        controller.restyle(.toggle(mark.marks))
      }
    }
  }
}

struct TurnIntoMenu: View {
  let controller: BlockTextController
  let place: TextBlockAccessibilityID.Bar

  var body: some View {
    let current = BlockKindChoice.allCases.first(where: isCurrent)
    Menu {
      ForEach(BlockKindChoice.allCases) { kind in
        ShadowMenuChoice(isSelected: kind == current, identifier: place.id("turn-into.row.\(kind.rawValue.lowercased())")) {
          controller.run(kind.command)
        } title: {
          if let look = kind.look { Text(look.name) }
        }
        .disabled(controller.input.commands?.canPerform(kind.command) == false)
      }
      .shadowMenuContent()
    } label: {
      Label {
        Text("Turn Into", tableName: "TextBlock")
      } icon: {
        Image(systemName: current?.look?.systemImage ?? "paragraphsign")
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: IconButton.side, minHeight: IconButton.side)
      .contentShape(Rectangle())
    }
    .formatMenu(Text("Turn Into", tableName: "TextBlock"), identifier: place.id("turn-into"))
  }

  private func isCurrent(_ kind: BlockKindChoice) -> Bool { controller.input.commands?.isActive(kind.command) ?? kind.matches(controller.role) }
}

struct TextColorMenu: View {
  let controller: BlockTextController
  let place: TextBlockAccessibilityID.Bar

  var body: some View {
    let style = controller.selectionStyle
    Menu {
      Group {
        Section {
          choices(style.color, "color") { controller.restyle(.color($0)) }
        } header: {
          Text("Text color", tableName: "TextBlock")
        }
        Section {
          choices(style.highlight, "highlight") { controller.restyle(.highlight($0)) }
        } header: {
          Text("Highlight color", tableName: "TextBlock")
        }
      }
      .shadowMenuContent()
    } label: {
      Label {
        Text("Color", tableName: "TextBlock")
      } icon: {
        Image(systemName: style.highlight == nil ? "paintpalette" : "highlighter")
          .foregroundStyle((style.color ?? style.highlight).map { FolioPalette.hue($0) } ?? ShadowColor.textPrimary)
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: IconButton.side, minHeight: IconButton.side)
      .contentShape(Rectangle())
    }
    .formatMenu(Text("Color", tableName: "TextBlock"), identifier: place.id("color"))
  }

  @ViewBuilder
  private func choices(_ current: FolioColor?, _ key: String, _ choose: @escaping (FolioColor?) -> Void) -> some View {
    ForEach([nil] + FolioColor.allCases.map(Optional.some), id: \.self) { color in
      Button {
        choose(color)
      } label: {
        Label {
          color.map { Text(FolioPalette.name($0)) } ?? Text("No Color", tableName: "TextBlock")
        } icon: {
          Self.swatch(color, isSelected: current == color)
        }
        .labelStyle(.titleAndIcon)
      }
      .accessibilityAddTraits(current == color ? .isSelected : [])
      .accessibilityIdentifier(place.id("\(key).row.\(color?.rawValue ?? "none")"))
    }
  }

  /// A menu draws a symbol in the color of its words, unless it is a picture already.
  private static func swatch(_ color: FolioColor?, isSelected: Bool) -> Image {
    let name = color == nil ? (isSelected ? "checkmark.circle" : "circle") : (isSelected ? "checkmark.circle.fill" : "circle.fill")
    let hue = BlockTextColor(color.map { FolioPalette.hue($0) } ?? ShadowColor.textSecondary)
    #if canImport(UIKit)
      return Image(uiImage: (UIImage(systemName: name) ?? UIImage()).withTintColor(hue, renderingMode: .alwaysOriginal))
    #else
      let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [hue]))
      return Image(nsImage: symbol ?? NSImage())
    #endif
  }
}

struct LinkButton: View {
  let controller: BlockTextController
  let place: TextBlockAccessibilityID.Bar

  var body: some View {
    let isLink = controller.selectionStyle.isLink
    FormatButton(title: Text(LinkWords.title(isLink: isLink)), systemImage: "link", identifier: place.id("link"), isOn: isLink) { controller.openLinkEditor() }
  }
}

struct ClearFormattingButton: View {
  let controller: BlockTextController
  let place: TextBlockAccessibilityID.Bar

  var body: some View {
    FormatButton(
      title: Text("Clear Formatting", tableName: "TextBlock"), systemImage: "eraser", identifier: place.id("clear-formatting"),
      isEnabled: controller.selectionStyle.isFormatted
    ) {
      controller.restyle(.clear)
    }
  }
}

extension View {
  fileprivate func formatMenu(_ title: Text, identifier: String) -> some View {
    menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .fixedSize()
      .help(title)
      .accessibilityLabel(title)
      .accessibilityIdentifier(identifier)
  }
}
