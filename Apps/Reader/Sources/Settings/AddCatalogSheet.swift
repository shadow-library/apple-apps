import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct AddCatalogSheet: View {
  let onAdded: (UUID) -> Void
  @State private var model: AddCatalogModel
  @FocusState private var focus: CatalogField?
  @Environment(\.dismiss) private var dismiss

  init(service: CatalogService, onAdded: @escaping (UUID) -> Void = { _ in }) {
    self.onAdded = onAdded
    _model = State(initialValue: AddCatalogModel(service: service))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        SettingsField(label: Text("Location", tableName: "Settings")) {
          Picker(selection: $model.access) {
            ForEach(CatalogAccess.allCases, id: \.self) { access in
              accessTitle(access).tag(access).accessibilityIdentifier(SettingsAccessibilityID.addAccessOption(access.rawValue))
            }
          } label: {
            Text("Location", tableName: "Settings")
          }
          .catalogSegments()
          .accessibilityIdentifier(SettingsAccessibilityID.addAccess)
        }
        switch model.access {
        case .web: webFields
        case .s3: CatalogS3Fields(model: model, focus: $focus)
        case .gitHub: CatalogGitHubFields(model: model, focus: $focus)
        }
        testSection
        SettingsField(label: Text("Name", tableName: "Settings")) {
          TextField(text: $model.name, prompt: model.passed.map { Text(verbatim: $0.name) } ?? Text("Shown in Browse", tableName: "Settings")) {
            Text("Name", tableName: "Settings")
          }
          .shadowField(identifier: SettingsAccessibilityID.addName)
        }
        if let failure = model.addFailure {
          ShadowCallout(Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: SettingsAccessibilityID.addFailure)
        }
        Text(
          "Access tokens and storage keys stay in this device’s Keychain, are never synced, and are used only for the address you saved them for. Adding a catalog shows its name, size and operator contact before anything is stored.",
          tableName: "Settings"
        )
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(SettingsAccessibilityID.addPrivacy)
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .shadowSheetHeader(
      Text("Add Catalog", tableName: "Settings"),
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Settings"), identifier: SettingsAccessibilityID.addCancel) {
        model.cancel()
        dismiss()
      },
      confirm: ShadowSheetConfirm(Text("Add", tableName: "Settings"), isDisabled: !model.canAdd, submitShortcut: true, identifier: SettingsAccessibilityID.addConfirm) {
        Task {
          guard let added = await model.add() else { return }
          onAdded(added)
          dismiss()
        }
      }
    )
    .shadowSheetStyle(.form)
    .interactiveDismissDisabled(model.isAdding)
    .onDisappear { model.forgetSecrets() }
  }

  @ViewBuilder
  private var webFields: some View {
    SettingsField(label: Text("Address", tableName: "Settings")) {
      TextField(text: $model.address, prompt: Text(verbatim: "https://")) { Text("Address", tableName: "Settings") }
        .textContentType(.URL)
        .autocorrectionDisabled()
        #if os(iOS)
          .keyboardType(.URL)
          .textInputAutocapitalization(.never)
        #endif
        .shadowField(identifier: SettingsAccessibilityID.addAddress)
        .shadowValidation(model.addressProblem.map { Text(verbatim: CatalogAddress.message($0)) }, identifier: SettingsAccessibilityID.addAddressError)
    }
    SettingsField(label: Text("Access token (optional)", tableName: "Settings")) {
      SecureField(text: $model.token, prompt: Text("Only for a private catalog", tableName: "Settings")) { Text("Access token", tableName: "Settings") }
        .catalogSecretField()
        .shadowField(identifier: SettingsAccessibilityID.addToken)
        .shadowValidation(
          model.tokenInput == .invalid ? Text("This doesn’t look like an access token. Paste it as the catalog gave it.", tableName: "Settings") : nil,
          identifier: SettingsAccessibilityID.addTokenError)
    }
  }

  private func accessTitle(_ access: CatalogAccess) -> Text {
    switch access {
    case .web: Text("Web Address", tableName: "Settings")
    case .s3: Text("S3 Storage", tableName: "Settings")
    case .gitHub: Text("GitHub", tableName: "Settings")
    }
  }

  private var stillNeeded: String? {
    model.missing.isEmpty ? nil : String(localized: "Still needed to test: \(CatalogField.names(model.missing)).", table: "Settings")
  }

  @ViewBuilder
  private var testSection: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      HStack(spacing: Spacing.space3) {
        Button {
          model.runTest()
          if let issue = model.issue { focus = issue.field }
        } label: {
          Text("Test Connection", tableName: "Settings")
        }
        .buttonStyle(.shadowTinted)
        .disabled(!model.canTest)
        .accessibilityHint(Text(verbatim: stillNeeded ?? ""))
        .accessibilityIdentifier(SettingsAccessibilityID.addTest)
        if model.test == .testing {
          ProgressView().controlSize(.small).accessibilityIdentifier(SettingsAccessibilityID.addTesting)
        }
      }
      if let stillNeeded {
        Text(verbatim: stillNeeded)
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(SettingsAccessibilityID.addStillNeeded)
      }
      switch model.test {
      case .idle, .testing:
        Text("The test fetches only the catalog’s index. Add stays off until it passes.", tableName: "Settings")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
      case .passed(let probe):
        ShadowCallout(
          Text("\(probe.name) answered", tableName: "Settings"),
          message: Text("\(probe.count) novels at \(CatalogAddress.host(of: probe.url)). Run by \(probe.contact).", tableName: "Settings"), intent: .success,
          systemImage: "checkmark.seal", identifier: SettingsAccessibilityID.addTestResult)
      case .failed(let failure):
        ShadowCallout(
          Text(verbatim: failure.headline), message: failure.detail.map { Text("Code: \($0)", tableName: "Settings") }, intent: .danger,
          identifier: SettingsAccessibilityID.addTestFailure)
      }
    }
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

extension View {
  /// `oneTimeCode` keeps the system from offering to save a token or key to Passwords, which would sync it through iCloud Keychain.
  func catalogSecretField() -> some View {
    autocorrectionDisabled()
      .textContentType(.oneTimeCode)
      #if os(iOS)
        .textInputAutocapitalization(.never)
      #endif
  }
}
