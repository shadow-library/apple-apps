import ShadowDesignSystem
import SwiftUI

struct CatalogPicker<Value: Hashable>: View {
  enum Style {
    case segments
    case menu
  }

  let label: Text
  @Binding var selection: Value
  let options: [Value]
  var style = Style.menu
  let identifier: String
  let optionIdentifier: (Value) -> String
  let title: (Value) -> Text
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  /// A segmented control's text neither grows nor wraps, so a menu takes its place at accessibility sizes.
  var body: some View {
    if style == .segments, !dynamicTypeSize.isAccessibilitySize {
      picker.pickerStyle(.segmented).accessibilityIdentifier(identifier)
    } else {
      menu.accessibilityIdentifier(identifier)
    }
  }

  private var picker: some View {
    Picker(selection: $selection) {
      ForEach(options, id: \.self) { option in
        title(option).tag(option).accessibilityIdentifier(optionIdentifier(option))
      }
    } label: {
      label
    }
    .labelsHidden()
  }

  #if os(iOS)
    /// A menu picker's own button cuts off a value that wraps, and an inline picker in a menu drops its options' identifiers.
    private var menu: some View {
      Menu {
        ForEach(options, id: \.self) { option in
          Toggle(isOn: Binding(get: { selection == option }, set: { _ in selection = option })) { title(option) }
            .accessibilityIdentifier(optionIdentifier(option))
        }
      } label: {
        HStack(spacing: Spacing.space2) {
          title(selection).foregroundStyle(ShadowColor.textPrimary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(ShadowColor.textSecondary)
        }
        .shadowFont(.body)
        .padding(.vertical, Spacing.space2)
        .shadowField(isFocused: false)
      }
      .accessibilityLabel(label)
      .accessibilityValue(title(selection))
    }
  #else
    private var menu: some View { picker.pickerStyle(.menu) }
  #endif
}
