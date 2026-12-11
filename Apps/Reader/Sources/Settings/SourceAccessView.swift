import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SourceAccessView: View {
  let source: CatalogSourceSummary
  let state: CredentialState
  let model: SourcesModel
  @State private var issue: CatalogFieldIssue?
  @FocusState private var focus: CatalogField?

  private var form: SourceAccessForm { model.accessForm(of: source) }

  private var editedForm: Binding<SourceAccessForm> {
    Binding(get: { form }, set: { model.edit($0, of: source) })
  }

  var body: some View {
    let access = SourceAccess(url: source.url, state: state)
    SettingsField(label: Text("Access", tableName: "Settings")) {
      if state == .elsewhere {
        ShadowCallout(
          Text("Saved for another address", tableName: "Settings"), message: status(access), intent: .warning, identifier: SettingsAccessibilityID.sourceElsewhere)
      } else {
        status(access)
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .accessibilityIdentifier(SettingsAccessibilityID.sourceTokenStatus)
      }
      VStack(alignment: .leading, spacing: Spacing.space4) {
        if access.offersKinds { kindPicker(access) }
        switch form.kind(for: access) {
        case .token: tokenField
        case .keys: keyFields(access)
        }
        buttons(access)
        if let stillNeeded = stillNeeded(access) {
          Text(verbatim: stillNeeded)
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(SettingsAccessibilityID.sourceStillNeeded)
        }
      }
    }
    .onChange(of: form) { issue = nil }
    .onDisappear { model.forgetAccessForm(of: source.id) }
  }

  private func kindPicker(_ access: SourceAccess) -> some View {
    Picker(selection: Binding(get: { form.kind(for: access) }, set: { if $0 != form.kind(for: access) { editedForm.wrappedValue.choose($0) } })) {
      Text("Token", tableName: "Settings").tag(SourceAccessForm.Kind.token).accessibilityIdentifier(SettingsAccessibilityID.sourceAccessOption("token"))
      Text("Keys", tableName: "Settings").tag(SourceAccessForm.Kind.keys).accessibilityIdentifier(SettingsAccessibilityID.sourceAccessOption("keys"))
    } label: {
      Text("Access", tableName: "Settings")
    }
    .catalogSegments()
    .accessibilityIdentifier(SettingsAccessibilityID.sourceAccess)
  }

  private var tokenField: some View {
    let isInvalid = CatalogTokenInput(form.token) == .invalid
    return CatalogEntryField(
      field: .token, title: Text("Access token", tableName: "Settings"), text: editedForm.token, prompt: Text("Paste a new token", tableName: "Settings"), isSecret: true,
      problem: isInvalid ? CatalogFieldIssue.token.message : nil, focus: $focus,
      identifier: SettingsAccessibilityID.sourceToken, errorIdentifier: SettingsAccessibilityID.sourceTokenError)
  }

  @ViewBuilder
  private func keyFields(_ access: SourceAccess) -> some View {
    if access.asksForRegion {
      CatalogEntryField(
        field: .region, title: Text("Region", tableName: "Settings"), text: Binding(get: { form.region ?? access.savedRegion }, set: { editedForm.wrappedValue.region = $0 }),
        prompt: Text(verbatim: "eu-west-1"), problem: issue?.message(for: .region), focus: $focus, identifier: SettingsAccessibilityID.sourceRegion,
        errorIdentifier: SettingsAccessibilityID.sourceRegionError)
    }
    CatalogKeyFields(
      keys: editedForm.keys, isCloudflare: access.service == .cloudflare, issue: issue, focus: $focus,
      identifiers: CatalogKeyFields.Identifiers(
        accessKeyID: SettingsAccessibilityID.sourceKeyID, accessKeyIDError: SettingsAccessibilityID.sourceKeyIDError, accessKeyIDHint: SettingsAccessibilityID.sourceKeyIDHint,
        secretAccessKey: SettingsAccessibilityID.sourceSecret, secretAccessKeyError: SettingsAccessibilityID.sourceSecretError))
  }

  private func buttons(_ access: SourceAccess) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Spacing.space3) { buttonPair(access) }
      VStack(alignment: .leading, spacing: Spacing.space3) { buttonPair(access) }
    }
  }

  @ViewBuilder
  private func buttonPair(_ access: SourceAccess) -> some View {
    let kind = form.kind(for: access)
    Button {
      save(access)
    } label: {
      switch kind {
      case .token: Text("Save Token", tableName: "Settings")
      case .keys: Text("Save Keys", tableName: "Settings")
      }
    }
    .buttonStyle(.shadowTinted)
    .disabled(!form.isComplete(for: access))
    .accessibilityHint(Text(verbatim: stillNeeded(access) ?? ""))
    .accessibilityIdentifier(kind == .token ? SettingsAccessibilityID.sourceSaveToken : SettingsAccessibilityID.sourceSaveKeys)
    if let title = removalTitle {
      Button(role: .destructive) {
        model.removeCredential(for: source.id)
      } label: {
        title
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(SettingsAccessibilityID.sourceRemoveToken)
    }
  }

  private func stillNeeded(_ access: SourceAccess) -> String? {
    guard form.kind(for: access) == .keys else { return nil }
    let missing = form.missingForKeys(access)
    return missing.isEmpty ? nil : String(localized: "Still needed to save: \(CatalogField.names(missing)).", table: "Settings")
  }

  private func save(_ access: SourceAccess) {
    do throws(CatalogFieldIssue) {
      _ = model.save(try form.credential(for: access), for: source)
    } catch {
      issue = error
      focus = error.field
    }
  }

  private func status(_ access: SourceAccess) -> Text {
    switch state {
    case .token: Text("A token is saved on this device. It’s never shown or synced.", tableName: "Settings")
    case .keys: Text("Storage keys are saved on this device. They’re never shown or synced.", tableName: "Settings")
    case .absent where access.isGitHub:
      Text("No token is saved on this device. GitHub needs one on each device you read this catalog on.", tableName: "Settings")
    case .absent where access.service != nil:
      Text("No keys are saved on this device. A private bucket needs them on each device; a public one needs none.", tableName: "Settings")
    case .absent: Text("No token or keys are saved on this device. Public catalogs need none.", tableName: "Settings")
    case .elsewhere:
      Text(
        "The token or keys on this device were saved for another address, so they aren’t sent and nothing is asked of this catalog. Its address is now “\(CatalogAddress.display(source.url))”. Enter them again only if you trust that address, or remove them.",
        tableName: "Settings")
    case .damaged: Text("What’s saved for this catalog on this device can’t be read. Save it again, or remove it.", tableName: "Settings")
    case .unavailable: Text("This device’s Keychain can’t be read.", tableName: "Settings")
    }
  }

  private var removalTitle: Text? {
    switch state {
    case .absent: nil
    case .token: Text("Remove Token", tableName: "Settings")
    case .keys: Text("Remove Keys", tableName: "Settings")
    case .elsewhere, .damaged, .unavailable: Text("Remove Saved Access", tableName: "Settings")
    }
  }
}
