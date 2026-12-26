import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct AddCatalogSheet: View {
  let onAdded: (UUID) -> Void
  @State private var model: AddCatalogModel
  @FocusState private var focus: CatalogField?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private enum Answer: Hashable {
    case test
    case add
  }

  init(service: CatalogService, onAdded: @escaping (UUID) -> Void = { _ in }) {
    self.onAdded = onAdded
    _model = State(initialValue: AddCatalogModel(service: service))
  }

  var body: some View {
    ScrollViewReader { scroll in
      form
        .keepsVisible($focus, in: scroll, reduceMotion: reduceMotion)
        .onChange(of: model.test.isAnswered) { if model.test.isAnswered { scroll.show(Answer.test, at: .top, reduceMotion: reduceMotion) } }
        .onChange(of: model.addFailure) { if model.addFailure != nil { scroll.show(Answer.add, at: .top, reduceMotion: reduceMotion) } }
    }
    .environment(\.catalogFields, model.fields)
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

  private var form: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        SettingsField(label: Text("Location", tableName: "Settings")) {
          CatalogPicker(
            label: Text("Location", tableName: "Settings"), selection: $model.access, options: CatalogAccess.allCases, style: .segments,
            identifier: SettingsAccessibilityID.addAccess, optionIdentifier: { SettingsAccessibilityID.addAccessOption($0.rawValue) }, title: accessTitle)
        }
        switch model.access {
        case .web: webFields
        case .s3: CatalogS3Fields(model: model, focus: $focus)
        case .gitHub: CatalogGitHubFields(model: model, focus: $focus)
        }
        testSection
        SettingsField(label: Text("Name", tableName: "Settings")) {
          TextField(text: $model.name, prompt: (model.passed.map { Text(verbatim: $0.name) } ?? Text("Shown in Browse", tableName: "Settings")).shadowPrompt()) {
            Text("Name", tableName: "Settings")
          }
          .submitLabel(.done)
          .focused($focus, equals: .name)
          .shadowField(isFocused: focus == .name, identifier: SettingsAccessibilityID.addName)
        }
        .id(CatalogField.name)
        if let failure = model.addFailure {
          ShadowCallout(Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: SettingsAccessibilityID.addFailure)
            .id(Answer.add)
        }
        SettingsNote(
          Text(
            "Access tokens and storage keys stay in this device’s Keychain, are never synced, and are used only for the address you saved them for. Adding a catalog shows its name, size and operator contact before anything is stored.",
            tableName: "Settings"), identifier: SettingsAccessibilityID.addPrivacy)
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
  }

  @ViewBuilder
  private var webFields: some View {
    CatalogEntryField(
      field: .address, title: Text("Address", tableName: "Settings"), text: $model.address, prompt: "https://catalog.example.com",
      problem: model.addressProblem.map(CatalogAddress.message), focus: $focus, identifier: SettingsAccessibilityID.addAddress,
      errorIdentifier: SettingsAccessibilityID.addAddressError)
    CatalogEntryField(
      field: .token, title: Text("Access token (optional)", tableName: "Settings"), text: $model.token,
      prompt: String(localized: "Only for a private catalog", table: "Settings"),
      problem: model.tokenInput == .invalid ? String(localized: "This doesn’t look like an access token. Paste it as the catalog gave it.", table: "Settings") : nil, focus: $focus,
      identifier: SettingsAccessibilityID.addToken, errorIdentifier: SettingsAccessibilityID.addTokenError)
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
          focus = model.issue?.field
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
        SettingsNote(Text(verbatim: stillNeeded), identifier: SettingsAccessibilityID.addStillNeeded)
      }
      switch model.test {
      case .idle, .testing:
        Text("The test fetches only the catalog’s index. Add stays off until it passes.", tableName: "Settings")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
      case .passed(let probe):
        ShadowCallout(
          Text("\(probe.name) answered", tableName: "Settings"),
          message: answer(probe, address: CatalogAddress.breakable).accessibilityLabel(answer(probe) { $0 }), intent: .success, systemImage: "checkmark.seal",
          identifier: SettingsAccessibilityID.addTestResult
        )
        .id(Answer.test)
      case .failed(let failure):
        ShadowCallout(
          Text(verbatim: failure.headline), message: failure.detail.map { Text("Code: \($0)", tableName: "Settings") }, intent: .danger,
          identifier: SettingsAccessibilityID.addTestFailure
        )
        .id(Answer.test)
      }
    }
  }

  private func answer(_ probe: CatalogProbe, address: (String) -> String) -> Text {
    Text("\(probe.count) novels at \(address(CatalogAddress.host(of: probe.url))).\nRun by \(address(probe.contact)).", tableName: "Settings")
  }
}
