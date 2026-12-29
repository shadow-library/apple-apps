import ShadowDesignSystem
import SwiftUI

struct AppearanceSheet: View {
  @Bindable var model: ReaderModel
  let palette: (ReaderTheme) -> ReaderPalette
  @State private var saved: ReadingAppearance
  @State private var savedScope: AppearanceScope
  @State private var isCancelled = false
  @State private var asksOtherDevices: Bool
  @State private var savedAsksOtherDevices: Bool
  @Environment(\.dismiss) private var dismiss

  init(model: ReaderModel, palette: @escaping (ReaderTheme) -> ReaderPalette) {
    self.model = model
    self.palette = palette
    _saved = State(initialValue: model.appearance)
    _savedScope = State(initialValue: model.appearanceScope)
    _asksOtherDevices = State(initialValue: model.context.preferences.asksAboutOtherDevices)
    _savedAsksOtherDevices = State(initialValue: model.context.preferences.asksAboutOtherDevices)
  }

  var body: some View {
    Form {
      Section {
        themes
      } header: {
        ShadowSectionHeader(Text("Theme", tableName: "Reader"))
      }
      Section {
        text
      } header: {
        ShadowSectionHeader(Text("Text", tableName: "Reader"))
      }
      Section {
        layout
      } header: {
        ShadowSectionHeader(Text("Spacing and margins", tableName: "Reader"))
      }
      Section {
        reading
      } header: {
        ShadowSectionHeader(Text("Reading", tableName: "Reader"))
      }
      Section {
        Picker(selection: $model.appearanceScope) {
          ForEach(AppearanceScope.allCases) { scope in ReaderText.scope(scope).tag(scope) }
        } label: {
          Text("Use for", tableName: "Reader")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier(ReaderAccessibilityID.appearanceScope)
        Toggle(isOn: $asksOtherDevices) {
          Text("Ask when another device is further ahead", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.appearanceAskOtherDevices)
        .onChange(of: asksOtherDevices) { _, asks in model.context.preferences.asksAboutOtherDevices = asks }
      } header: {
        ShadowSectionHeader(Text("On this device", tableName: "Reader"))
      } footer: {
        ShadowSectionFooter(Text("Appearance is kept on this device and isn’t synced.", tableName: "Reader"))
      }
    }
    .formStyle(.grouped)
    .shadowSheetHeader(
      Text("Appearance", tableName: "Reader"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Reader"), identifier: ReaderAccessibilityID.appearanceCancel) {
        isCancelled = true
        model.revertAppearance(to: saved, scope: savedScope)
        model.context.preferences.asksAboutOtherDevices = savedAsksOtherDevices
        dismiss()
      },
      confirm: ShadowSheetConfirm(Text("Done", tableName: "Reader"), identifier: ReaderAccessibilityID.appearanceDone) { dismiss() }
    )
    .presentationDetents([.medium, .large])
    .presentationBackground(ShadowColor.surfaceRaised)
    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    .onDisappear {
      if !isCancelled { model.commitAppearance() }
    }
  }

  private var themes: some View {
    HStack(spacing: Spacing.space2) {
      ForEach(ReaderTheme.allCases) { theme in
        let colors = palette(theme)
        let isSelected = model.appearance.theme == theme
        Button {
          model.appearance.theme = theme
        } label: {
          VStack(spacing: Spacing.space1) {
            Text(verbatim: "Aa")
              .shadowFont(.title3)
              .fontDesign(.serif)
              .foregroundStyle(colors.text.color)
              .frame(maxWidth: .infinity, minHeight: ShadowMetrics.controlTouchLg)
              .background(colors.surface.color, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
              .overlay {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                  .strokeBorder(isSelected ? ShadowColor.accent : ShadowColor.borderSubtle, lineWidth: isSelected ? 2 : 1)
              }
            ReaderText.theme(theme)
              .shadowFont(.caption)
              .foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ReaderText.theme(theme))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(ReaderAccessibilityID.theme(theme.rawValue))
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
  }

  @ViewBuilder
  private var text: some View {
    Picker(selection: $model.appearance.typeface) {
      ForEach(ReaderTypeface.allCases) { typeface in ReaderText.typeface(typeface).tag(typeface) }
    } label: {
      Text("Font", tableName: "Reader")
    }
    .accessibilityIdentifier(ReaderAccessibilityID.appearanceTypeface)
    HStack {
      Text("Text size", tableName: "Reader")
      Spacer()
      Button {
        model.appearance = ReadingAppearance(copying: model.appearance) { $0.sizeStep -= 1 }
      } label: {
        Label {
          Text("Smaller", tableName: "Reader")
        } icon: {
          Image(systemName: "textformat.size.smaller")
        }
        .labelStyle(.iconOnly)
      }
      .buttonStyle(.shadowBordered)
      .disabled(model.appearance.sizeStep <= ReadingAppearance.sizeSteps.lowerBound)
      .accessibilityIdentifier(ReaderAccessibilityID.appearanceSmaller)
      Text(verbatim: model.appearance.sizeStep == 0 ? "0" : model.appearance.sizeStep.formatted(.number.sign(strategy: .always())))
        .monospacedDigit()
        .frame(minWidth: Spacing.space8)
        .accessibilityIdentifier(ReaderAccessibilityID.appearanceSize)
      Button {
        model.appearance = ReadingAppearance(copying: model.appearance) { $0.sizeStep += 1 }
      } label: {
        Label {
          Text("Larger", tableName: "Reader")
        } icon: {
          Image(systemName: "textformat.size.larger")
        }
        .labelStyle(.iconOnly)
      }
      .buttonStyle(.shadowBordered)
      .disabled(model.appearance.sizeStep >= ReadingAppearance.sizeSteps.upperBound)
      .accessibilityIdentifier(ReaderAccessibilityID.appearanceLarger)
    }
    Picker(selection: $model.appearance.alignment) {
      ForEach(ReaderAlignment.allCases) { alignment in ReaderText.alignment(alignment).tag(alignment) }
    } label: {
      Text("Alignment", tableName: "Reader")
    }
    .pickerStyle(.segmented)
    .accessibilityIdentifier(ReaderAccessibilityID.appearanceAlignment)
    Toggle(isOn: $model.appearance.hyphenation) {
      Text("Hyphenation", tableName: "Reader")
    }
    .accessibilityIdentifier(ReaderAccessibilityID.appearanceHyphenation)
    Toggle(isOn: $model.appearance.indentsParagraphs) {
      Text("Indent paragraphs", tableName: "Reader")
    }
    .accessibilityIdentifier(ReaderAccessibilityID.appearanceIndent)
  }

  @ViewBuilder
  private var layout: some View {
    ShadowButtonRow(spacing: Spacing.space2, fillsWidth: true) {
      ForEach(AppearancePreset.allCases) { preset in
        Button {
          model.appearance = model.appearance.applying(preset)
        } label: {
          ReaderText.preset(preset).lineLimit(1).frame(maxWidth: .infinity)
        }
        .buttonStyle(model.appearance.matches(preset) ? .shadowTinted : .shadowBordered)
        .accessibilityAddTraits(model.appearance.matches(preset) ? .isSelected : [])
        .accessibilityIdentifier(ReaderAccessibilityID.preset(preset.rawValue))
      }
    }
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    slider(Text("Line spacing", tableName: "Reader"), value: $model.appearance.lineHeight, in: ReadingAppearance.lineHeights, step: 0.05)
      .accessibilityIdentifier(ReaderAccessibilityID.appearanceLineHeight)
    slider(Text("Paragraph spacing", tableName: "Reader"), value: $model.appearance.paragraphSpacing, in: ReadingAppearance.paragraphSpacings, step: 0.1)
      .accessibilityIdentifier(ReaderAccessibilityID.appearanceParagraphSpacing)
    slider(Text("Margins", tableName: "Reader"), value: $model.appearance.margin, in: ReadingAppearance.margins, step: 2)
      .accessibilityIdentifier(ReaderAccessibilityID.appearanceMargins)
  }

  @ViewBuilder
  private var reading: some View {
    Picker(selection: $model.appearance.mode) {
      ForEach(ReadingMode.allCases) { mode in ReaderText.mode(mode).tag(mode) }
    } label: {
      Text("Mode", tableName: "Reader")
    }
    .pickerStyle(.segmented)
    .accessibilityIdentifier(ReaderAccessibilityID.appearanceMode)
    if model.appearance.mode == .paged {
      Picker(selection: $model.appearance.tapZones) {
        ForEach(TapZoneLayout.allCases) { layout in ReaderText.tapZones(layout).tag(layout) }
      } label: {
        Text("Tap zones", tableName: "Reader")
      }
      .accessibilityIdentifier(ReaderAccessibilityID.appearanceTapZones)
    }
    slider(Text("Dim the page", tableName: "Reader"), value: $model.appearance.dimming, in: ReadingAppearance.dimmings, step: 0.05)
      .accessibilityIdentifier(ReaderAccessibilityID.appearanceDimming)
  }

  private func slider(_ title: Text, value: Binding<Double>, in range: ClosedRange<Double>, step: Double) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      title.shadowFont(.subheadline)
      Slider(value: value, in: range, step: step) { title }
    }
  }
}

extension ReadingAppearance {
  init(copying appearance: ReadingAppearance, _ change: (inout ReadingAppearance) -> Void) {
    var copy = appearance
    change(&copy)
    self = copy.clamped()
  }
}
