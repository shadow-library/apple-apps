import ShadowDesignSystem
import SwiftUI

extension EnvironmentValues {
  /// The fields of the form on screen, in the order the keyboard's Next key visits them.
  @Entry var catalogFields: [CatalogField] = []
}

struct CatalogEntryField: View {
  let field: CatalogField
  let title: Text
  @Binding var text: String
  var prompt: String?
  var problem: String?
  let focus: FocusState<CatalogField?>.Binding
  let identifier: String
  let errorIdentifier: String
  @Environment(\.catalogFields) private var fields

  var body: some View {
    SettingsField(label: title) {
      entry
        .focused(focus, equals: field)
        .shadowField(isFocused: focus.wrappedValue == field, identifier: identifier)
        .shadowValidation(problem.map { Text(verbatim: $0) }, identifier: errorIdentifier)
    }
    .id(field)
  }

  private var isAddress: Bool { [.address, .endpoint].contains(field) }

  private var next: CatalogField? {
    fields.firstIndex(of: field).flatMap { fields.dropFirst($0 + 1).first }
  }

  @ViewBuilder
  private var entry: some View {
    if field.isSecret {
      secretEntry
    } else {
      TextField(text: $text, prompt: prompt.map { Text(verbatim: $0).shadowPrompt() }) { title }
        .autocorrectionDisabled()
        .textContentType(isAddress ? .URL : nil)
        .submitLabel(next == nil ? .done : .next)
        .onSubmit { focus.wrappedValue = next }
        #if os(iOS)
          .textInputAutocapitalization(.never)
          .keyboardType(isAddress ? .URL : .asciiCapable)
        #endif
    }
  }

  #if os(iOS)
    private var secretEntry: some View {
      CatalogSecretField(text: $text, prompt: prompt, returnKey: next == nil ? .done : .next) { focus.wrappedValue = next }
        .accessibilityLabel(title)
    }
  #else
    private var secretEntry: some View {
      SecureField(text: $text, prompt: prompt.map { Text(verbatim: $0).shadowPrompt() }) { title }
        .autocorrectionDisabled()
        .textContentType(.oneTimeCode)
        .onSubmit { focus.wrappedValue = next }
    }
  #endif
}

struct CatalogKeyFields: View {
  struct Identifiers {
    let accessKeyID: String
    let accessKeyIDError: String
    let accessKeyIDHint: String
    let secretAccessKey: String
    let secretAccessKeyError: String
  }

  @Binding var keys: CatalogKeysInput
  let provider: CatalogS3Form.Provider
  let issue: CatalogFieldIssue?
  let focus: FocusState<CatalogField?>.Binding
  let identifiers: Identifiers

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      CatalogEntryField(
        field: .accessKeyID, title: Text("Access key ID", tableName: "Settings"), text: $keys.accessKeyID, prompt: prompts.accessKeyID,
        problem: issue?.message(for: .accessKeyID), focus: focus, identifier: identifiers.accessKeyID, errorIdentifier: identifiers.accessKeyIDError)
      if let hint { SettingsNote(Text(verbatim: hint), identifier: identifiers.accessKeyIDHint) }
    }
    CatalogEntryField(
      field: .secretAccessKey, title: Text("Secret access key", tableName: "Settings"), text: $keys.secretAccessKey, prompt: prompts.secretAccessKey,
      problem: issue?.message(for: .secretAccessKey), focus: focus, identifier: identifiers.secretAccessKey, errorIdentifier: identifiers.secretAccessKeyError)
  }

  private var prompts: (accessKeyID: String, secretAccessKey: String) {
    switch provider {
    case .amazon: ("AKIA…", String(localized: "40 characters", table: "Settings"))
    case .cloudflare: (String(localized: "32 digits and letters", table: "Settings"), String(localized: "64 digits and letters", table: "Settings"))
    case .google: ("GOOG…", String(localized: "40 characters", table: "Settings"))
    case .other: (String(localized: "As the service gave it", table: "Settings"), String(localized: "As the service gave it", table: "Settings"))
    }
  }

  private var hint: String? {
    provider == .cloudflare && focus.wrappedValue != .accessKeyID ? keys.cloudflareHint : nil
  }
}

struct SettingsField<Content: View>: View {
  let label: Text
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      label.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      content
    }
  }
}

struct SettingsNote: View {
  let text: Text
  let identifier: String

  init(_ text: Text, identifier: String) {
    self.text = text
    self.identifier = identifier
  }

  var body: some View {
    text
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      .accessibilityIdentifier(identifier)
  }
}

extension View {
  /// On a scroll view: keeps the field being typed in clear of the keyboard, which can take its space only after the field has the focus. While the keyboard
  /// leaves, the field just left still counts as focused, so the space it gives back must not scroll there.
  func keepsVisible(_ focus: FocusState<CatalogField?>.Binding, in scroll: ScrollViewProxy, reduceMotion: Bool) -> some View {
    let show = {
      if let field = focus.wrappedValue { scroll.show(field, at: .center, reduceMotion: reduceMotion) }
    }
    return onChange(of: focus.wrappedValue) { show() }
      .onScrollGeometryChange(for: CGFloat.self) { geometry in
        geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
      } action: { before, now in
        if now < before { show() }
      }
  }
}

extension ScrollViewProxy {
  func show(_ target: some Hashable, at anchor: UnitPoint, reduceMotion: Bool) {
    withAnimation(reduceMotion ? nil : .default) { scrollTo(target, anchor: anchor) }
  }
}
