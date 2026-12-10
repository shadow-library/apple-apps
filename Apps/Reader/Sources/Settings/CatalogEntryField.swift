import ShadowDesignSystem
import SwiftUI

struct CatalogEntryField: View {
  let field: CatalogField
  let title: Text
  @Binding var text: String
  var prompt: Text?
  var isSecret = false
  let problem: String?
  let focus: FocusState<CatalogField?>.Binding
  let identifier: String
  let errorIdentifier: String

  var body: some View {
    SettingsField(label: title) {
      entry
        .focused(focus, equals: field)
        .shadowField(isFocused: focus.wrappedValue == field, identifier: identifier)
        .shadowValidation(problem.map { Text(verbatim: $0) }, identifier: errorIdentifier)
    }
  }

  @ViewBuilder
  private var entry: some View {
    if isSecret {
      SecureField(text: $text, prompt: prompt) { title }.catalogSecretField()
    } else {
      TextField(text: $text, prompt: prompt) { title }
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
          .keyboardType(field == .endpoint ? .URL : .asciiCapable)
        #endif
    }
  }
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
  let isCloudflare: Bool
  let issue: CatalogFieldIssue?
  let focus: FocusState<CatalogField?>.Binding
  let identifiers: Identifiers

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      CatalogEntryField(
        field: .accessKeyID, title: Text("Access key ID", tableName: "Settings"), text: $keys.accessKeyID, isSecret: true, problem: issue?.message(for: .accessKeyID),
        focus: focus, identifier: identifiers.accessKeyID, errorIdentifier: identifiers.accessKeyIDError)
      if let hint {
        Text(verbatim: hint)
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(identifiers.accessKeyIDHint)
      }
    }
    CatalogEntryField(
      field: .secretAccessKey, title: Text("Secret access key", tableName: "Settings"), text: $keys.secretAccessKey, isSecret: true,
      problem: issue?.message(for: .secretAccessKey), focus: focus, identifier: identifiers.secretAccessKey, errorIdentifier: identifiers.secretAccessKeyError)
  }

  private var hint: String? {
    isCloudflare && focus.wrappedValue != .accessKeyID ? keys.cloudflareHint : nil
  }
}

extension View {
  func catalogSegments() -> some View { modifier(CatalogSegments()) }
}

/// A segmented control's text neither grows nor wraps, so a menu takes its place at accessibility sizes.
private struct CatalogSegments: ViewModifier {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  func body(content: Content) -> some View {
    if dynamicTypeSize.isAccessibilitySize {
      content.pickerStyle(.menu).labelsHidden()
    } else {
      content.pickerStyle(.segmented).labelsHidden()
    }
  }
}
