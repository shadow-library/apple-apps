import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SourceAccessView: View {
  let source: CatalogSourceSummary
  let state: CredentialState
  let model: SourcesModel
  let focus: FocusState<CatalogField?>.Binding
  @State private var issue: CatalogFieldIssue?
  @State private var removing: CredentialState?

  private var form: SourceAccessForm { model.accessForm(of: source) }

  private var editedForm: Binding<SourceAccessForm> {
    Binding(get: { form }, set: { model.edit($0, of: source) })
  }

  var body: some View {
    let access = SourceAccess(url: source.url, state: state)
    SettingsField(label: Text("Access", tableName: "Settings")) {
      if state == .elsewhere {
        elsewhere
      } else {
        SettingsNote(status(access), identifier: SettingsAccessibilityID.sourceTokenStatus)
      }
      VStack(alignment: .leading, spacing: Spacing.space4) {
        if access.offersKinds { kindPicker(access) }
        switch form.kind(for: access) {
        case .token: tokenField
        case .keys: keyFields(access)
        }
        buttons(access)
        if let stillNeeded = stillNeeded(access) {
          SettingsNote(Text(verbatim: stillNeeded), identifier: SettingsAccessibilityID.sourceStillNeeded)
        }
      }
      .padding(.top, Spacing.space2)
    }
    .environment(\.catalogFields, form.fields(for: access))
    .onChange(of: form) { issue = nil }
    .onDisappear { model.forgetAccessForm(of: source.id) }
    .shadowAlert(
      Text("Remove what’s saved for this catalog?", tableName: "Settings"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { state in
      Button(role: .destructive) {
        model.removeCredential(for: source.id)
      } label: {
        Self.removalTitle(state)
      }
      .accessibilityIdentifier(SettingsAccessibilityID.sourceRemoveAccessConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.sourceRemoveAccessCancel)
    } message: { _ in
      Text("It’s deleted from this device’s Keychain. To read a private catalog here again, you enter it again.", tableName: "Settings")
    }
  }

  private var elsewhere: some View {
    let refusal = model.accessRefusal(of: source.id)
    let address = CatalogAddress.display(source.url)
    return ShadowCallout(
      refusal == nil ? Text("Saved for another address", tableName: "Settings") : Text("Not refreshed: saved for another address", tableName: "Settings"),
      message: elsewhereMessage(address: CatalogAddress.breakable(address), refusal: refusal).accessibilityLabel(elsewhereMessage(address: address, refusal: refusal)),
      intent: .warning, identifier: SettingsAccessibilityID.sourceElsewhere)
  }

  private func elsewhereMessage(address: String, refusal: String?) -> Text {
    guard let refusal else { return elsewhereText(address: address) }
    return Text("\(elsewhereText(address: address))\nCode: \(refusal)", tableName: "Settings")
  }

  private func elsewhereText(address: String) -> Text {
    Text(
      "The token or keys on this device were saved for another address, so they aren’t sent and nothing is asked of this catalog. Its address is now “\(address)”. Enter them again only if you trust that address, or remove them.",
      tableName: "Settings")
  }

  private func kindPicker(_ access: SourceAccess) -> some View {
    CatalogPicker(
      label: Text("Access", tableName: "Settings"),
      selection: Binding(get: { form.kind(for: access) }, set: { if $0 != form.kind(for: access) { editedForm.wrappedValue.choose($0) } }),
      options: SourceAccessForm.Kind.allCases, style: .segments, identifier: SettingsAccessibilityID.sourceAccess,
      optionIdentifier: { SettingsAccessibilityID.sourceAccessOption($0.rawValue) },
      title: { $0 == .token ? Text("Token", tableName: "Settings") : Text("Keys", tableName: "Settings") })
  }

  private var tokenField: some View {
    let isInvalid = CatalogTokenInput(form.token) == .invalid
    return CatalogEntryField(
      field: .token, title: Text("Access token", tableName: "Settings"), text: editedForm.token, prompt: String(localized: "Paste a new token", table: "Settings"),
      problem: isInvalid ? CatalogFieldIssue.token.message : nil, focus: focus,
      identifier: SettingsAccessibilityID.sourceToken, errorIdentifier: SettingsAccessibilityID.sourceTokenError)
  }

  @ViewBuilder
  private func keyFields(_ access: SourceAccess) -> some View {
    if access.asksForRegion {
      CatalogEntryField(
        field: .region, title: Text("Region", tableName: "Settings"), text: Binding(get: { form.region ?? access.savedRegion }, set: { editedForm.wrappedValue.region = $0 }),
        prompt: "eu-west-1", problem: issue?.message(for: .region), focus: focus, identifier: SettingsAccessibilityID.sourceRegion,
        errorIdentifier: SettingsAccessibilityID.sourceRegionError)
    }
    CatalogKeyFields(
      keys: editedForm.keys, provider: CatalogS3Form.Provider(access.service), issue: issue, focus: focus,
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
    if state != .absent {
      Button(role: .destructive) {
        removing = state
      } label: {
        Self.removalTitle(state)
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
      if model.save(try form.credential(for: access), for: source) { focus.wrappedValue = nil }
    } catch {
      issue = error
      focus.wrappedValue = error.field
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
    case .elsewhere: elsewhereText(address: CatalogAddress.display(source.url))
    case .damaged: Text("What’s saved for this catalog on this device can’t be read. Save it again, or remove it.", tableName: "Settings")
    case .unavailable: Text("This device’s Keychain can’t be read.", tableName: "Settings")
    }
  }

  private static func removalTitle(_ state: CredentialState) -> Text {
    switch state {
    case .token: Text("Remove Token", tableName: "Settings")
    case .keys: Text("Remove Keys", tableName: "Settings")
    case .absent, .elsewhere, .damaged, .unavailable: Text("Remove Saved Access", tableName: "Settings")
    }
  }
}
