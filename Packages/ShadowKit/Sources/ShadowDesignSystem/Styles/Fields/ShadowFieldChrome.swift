import SwiftUI

struct ShadowFieldChrome<Leading: View, Trailing: View>: ViewModifier {
  let kind: ShadowFieldKind
  let leading: Leading
  let trailing: Trailing
  var isInvalid = false
  var externalFocus: Bool?
  var identifier: String?
  var accessoryRole = ShadowFieldAccessoryRole.affix

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.shadowValidationMessage) private var message
  @Environment(\.shadowValidationIdentifier) private var messageIdentifier
  @Environment(\.shadowPreviewFieldFocus) private var previewFocus
  @FocusState private var isFocused: Bool

  private var metrics: ShadowFieldMetrics { ShadowFieldMetrics(kind: kind) }
  private var hasAccessories: Bool { Leading.self != EmptyView.self || Trailing.self != EmptyView.self }

  private var phase: ShadowFieldPhase {
    ShadowFieldPhase(isFocused: previewFocus ?? externalFocus ?? isFocused, isInvalid: isInvalid || message != nil)
  }

  func body(content: Content) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      field(content)
      if let message { ShadowValidationMessage(message, identifier: messageIdentifier) }
    }
  }

  @ViewBuilder
  private func field(_ content: Content) -> some View {
    let metrics = metrics
    if metrics.usesNativeBezel && !hasAccessories {
      content
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
        .modifier(ShadowOwnFocus(isExternal: externalFocus != nil, binding: $isFocused))
        .shadowIdentifier(identifier)
        .overlay { if phase.isInvalid { invalidRing(metrics) } }
    } else {
      accessoryLayout(content, metrics)
        .padding(.horizontal, metrics.horizontalPadding)
        .padding(.vertical, metrics.verticalPadding)
        .frame(minHeight: metrics.minHeight, alignment: kind == .multiline ? .top : .center)
        .background { ShadowFieldSurface(phase: phase, metrics: metrics) }
        .opacity(isEnabled ? 1 : ShadowOpacity.disabled)
        .contentShape(.rect)
        .onTapGesture { if externalFocus == nil { isFocused = true } }
    }
  }

  private func editor(_ content: Content) -> some View {
    content
      .textFieldStyle(.plain)
      .modifier(ShadowOwnFocus(isExternal: externalFocus != nil, binding: $isFocused))
      .shadowIdentifier(identifier)
  }

  private func accessoryLayout(_ content: Content, _ metrics: ShadowFieldMetrics) -> some View {
    let isStacked = ShadowFieldAccessoryLayout.stacks(accessoryRole, hasAccessories: hasAccessories, dynamicTypeSize: dynamicTypeSize)
    let symbolSizes = accessoryRole == .symbol ? ...ShadowFieldAccessoryLayout.largestSymbolSize : ...DynamicTypeSize.accessibility5
    let layout =
      isStacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1))
      : AnyLayout(HStackLayout(alignment: kind == .multiline ? .top : .center, spacing: metrics.accessorySpacing))
    return layout {
      leading.foregroundStyle(ShadowColor.textSecondary).dynamicTypeSize(symbolSizes)
      editor(content).frame(maxWidth: .infinity, alignment: .leading)
      trailing.foregroundStyle(ShadowColor.textSecondary).frame(maxWidth: isStacked ? .infinity : nil, alignment: .leading).dynamicTypeSize(symbolSizes)
    }
  }

  private func invalidRing(_ metrics: ShadowFieldMetrics) -> some View {
    let shape = RoundedRectangle(cornerRadius: Radius.md + 1, style: .continuous)
    return ZStack {
      shape.inset(by: -metrics.haloWidth / 2).stroke(ShadowColor.focusFieldRingError, lineWidth: metrics.haloWidth)
      shape.strokeBorder(ShadowColor.dangerSolid, lineWidth: metrics.borderWidth)
    }
    .allowsHitTesting(false)
  }
}

nonisolated enum ShadowFieldAccessoryRole: Hashable {
  /// Words such as a unit, which move onto their own line when the text is large.
  case affix
  /// A magnifier or a button, which stays on the text's line and stops growing.
  case symbol
}

nonisolated enum ShadowFieldAccessoryLayout {
  static let largestSymbolSize = DynamicTypeSize.accessibility1

  static func stacks(_ role: ShadowFieldAccessoryRole = .affix, hasAccessories: Bool, dynamicTypeSize: DynamicTypeSize) -> Bool {
    role == .affix && hasAccessories && dynamicTypeSize.isAccessibilitySize
  }
}

private struct ShadowOwnFocus: ViewModifier {
  let isExternal: Bool
  var binding: FocusState<Bool>.Binding

  @ViewBuilder
  func body(content: Content) -> some View {
    if isExternal {
      content
    } else {
      content.focused(binding)
    }
  }
}

extension View {
  public func shadowField(isFocused: Bool? = nil, identifier: String? = nil) -> some View {
    modifier(ShadowFieldChrome(kind: .text, leading: EmptyView(), trailing: EmptyView(), externalFocus: isFocused, identifier: identifier))
  }

  public func shadowField<Trailing: View>(isFocused: Bool? = nil, identifier: String? = nil, @ViewBuilder trailing: () -> Trailing) -> some View {
    modifier(ShadowFieldChrome(kind: .text, leading: EmptyView(), trailing: trailing(), externalFocus: isFocused, identifier: identifier))
  }

  public func shadowField<Leading: View, Trailing: View>(
    isFocused: Bool? = nil,
    identifier: String? = nil,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder trailing: () -> Trailing
  ) -> some View {
    modifier(ShadowFieldChrome(kind: .text, leading: leading(), trailing: trailing(), externalFocus: isFocused, identifier: identifier))
  }

  func shadowFieldChrome<Leading: View, Trailing: View>(
    kind: ShadowFieldKind, leading: Leading, trailing: Trailing, isInvalid: Bool = false, isFocused: Bool? = nil, identifier: String? = nil,
    accessoryRole: ShadowFieldAccessoryRole = .affix
  ) -> some View {
    modifier(
      ShadowFieldChrome(
        kind: kind, leading: leading, trailing: trailing, isInvalid: isInvalid, externalFocus: isFocused, identifier: identifier, accessoryRole: accessoryRole))
  }
}
