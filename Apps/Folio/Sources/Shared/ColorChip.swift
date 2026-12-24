import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A tag, a choice or a status in its own color. The words carry the meaning; the color only repeats it.
struct ColorChip: View {
  let title: String
  let color: FolioColor?
  var showsDot = false

  var body: some View {
    HStack(spacing: Spacing.space1) {
      if showsDot {
        Circle().fill(FolioPalette.hue(color)).frame(width: Spacing.space2, height: Spacing.space2)
      }
      Text(verbatim: title).lineLimit(1)
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textPrimary)
    .padding(.horizontal, Spacing.space2)
    .padding(.vertical, Spacing.space05)
    .background(FolioPalette.tint(color), in: shape)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: title))
  }

  private var shape: AnyShape { showsDot ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)) }
}

/// The ten colors as a row of round buttons, and none.
struct ColorPickerRow: View {
  @Binding var selection: FolioColor?
  var allowsNone = true

  var body: some View {
    ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space2) {
      if allowsNone { swatch(nil) }
      ForEach(FolioColor.allCases, id: \.self) { swatch($0) }
    }
  }

  private func swatch(_ color: FolioColor?) -> some View {
    Button {
      selection = color
    } label: {
      ZStack {
        if let color {
          Circle().fill(FolioPalette.hue(color))
        } else {
          Circle().strokeBorder(ShadowColor.borderControl)
          Image(systemName: "slash.circle").foregroundStyle(ShadowColor.textSecondary)
        }
        if selection == color {
          Circle().strokeBorder(ShadowColor.focusRing, lineWidth: 2).padding(-3)
        }
      }
      .frame(width: Spacing.space6, height: Spacing.space6)
      .padding(Spacing.space1)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(color.map { Text(FolioPalette.name($0)) } ?? Text("No Color", tableName: "Shared"))
    .accessibilityAddTraits(selection == color ? .isSelected : [])
    .accessibilityIdentifier(SharedAccessibilityID.color(color?.rawValue ?? "none"))
  }
}
