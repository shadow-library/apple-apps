import ReaderCore
import ShadowDesignSystem
import ShadowSyncS3
import SwiftUI

struct CatalogS3Fields: View {
  @Bindable var model: AddCatalogModel
  let focus: FocusState<CatalogField?>.Binding

  var body: some View {
    SettingsField(label: Text("Provider", tableName: "Settings")) {
      CatalogPicker(
        label: Text("Provider", tableName: "Settings"), selection: $model.s3.provider, options: CatalogS3Form.Provider.allCases, identifier: SettingsAccessibilityID.addProvider,
        optionIdentifier: { SettingsAccessibilityID.addProviderOption($0.rawValue) }, title: { Text(verbatim: $0.name) })
    }
    switch model.s3.provider {
    case .amazon: region
    case .cloudflare:
      account
      jurisdiction
    case .google: EmptyView()
    case .other:
      entry(
        .endpoint, title: Text("Endpoint", tableName: "Settings"), text: $model.s3.endpoint, prompt: "https://s3.example.com", identifier: SettingsAccessibilityID.addEndpoint,
        errorIdentifier: SettingsAccessibilityID.addEndpointError)
      region
    }
    entry(
      .bucket, title: Text("Bucket", tableName: "Settings"), text: $model.s3.bucket, prompt: "my-novels", identifier: SettingsAccessibilityID.addBucket,
      errorIdentifier: SettingsAccessibilityID.addBucketError)
    if model.s3.provider == .other { addressing }
    entry(
      .folder, title: Text("Folder in the bucket (optional)", tableName: "Settings"), text: $model.s3.folder, prompt: "library", identifier: SettingsAccessibilityID.addFolder,
      errorIdentifier: SettingsAccessibilityID.addFolderError)
    SettingsNote(advice, identifier: SettingsAccessibilityID.addKeyAdvice)
    CatalogKeyFields(
      keys: $model.s3.keys, provider: model.s3.provider, issue: model.issue, focus: focus,
      identifiers: CatalogKeyFields.Identifiers(
        accessKeyID: SettingsAccessibilityID.addKeyID, accessKeyIDError: SettingsAccessibilityID.addKeyIDError, accessKeyIDHint: SettingsAccessibilityID.addKeyIDHint,
        secretAccessKey: SettingsAccessibilityID.addSecret, secretAccessKeyError: SettingsAccessibilityID.addSecretError))
  }

  private var region: some View {
    entry(
      .region, title: Text("Region", tableName: "Settings"), text: $model.s3.region, prompt: "eu-west-1", identifier: SettingsAccessibilityID.addRegion,
      errorIdentifier: SettingsAccessibilityID.addRegionError)
  }

  private var account: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      entry(
        .account, title: Text("Account ID", tableName: "Settings"), text: $model.s3.account, prompt: "0123456789abcdef…", identifier: SettingsAccessibilityID.addAccount,
        errorIdentifier: SettingsAccessibilityID.addAccountError)
      SettingsNote(
        Text("32 digits and letters. The R2 page of the Cloudflare dashboard shows it under Account Details.", tableName: "Settings"),
        identifier: SettingsAccessibilityID.addAccountHint)
    }
  }

  private var jurisdiction: some View {
    SettingsField(label: Text("Jurisdiction", tableName: "Settings")) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        CatalogPicker(
          label: Text("Jurisdiction", tableName: "Settings"), selection: $model.s3.jurisdiction, options: S3CatalogLocation.Jurisdiction.allCases,
          identifier: SettingsAccessibilityID.addJurisdiction, optionIdentifier: { SettingsAccessibilityID.addJurisdictionOption($0.rawValue) },
          title: { Text(verbatim: $0.name) })
        SettingsNote(
          Text("The one the bucket was created with. Leave None if you didn’t choose one.", tableName: "Settings"), identifier: SettingsAccessibilityID.addJurisdictionHint)
      }
    }
  }

  private var addressing: some View {
    SettingsField(label: Text("Addressing", tableName: "Settings")) {
      CatalogPicker(
        label: Text("Addressing", tableName: "Settings"), selection: $model.s3.addressing, options: [S3Configuration.AddressingStyle.path, .virtualHosted], style: .segments,
        identifier: SettingsAccessibilityID.addAddressing, optionIdentifier: { SettingsAccessibilityID.addAddressingOption($0 == .path ? "path" : "virtual-hosted") },
        title: { $0 == .path ? Text("Path-style", tableName: "Settings") : Text("Virtual-hosted", tableName: "Settings") })
    }
  }

  private func entry(_ field: CatalogField, title: Text, text: Binding<String>, prompt: String, identifier: String, errorIdentifier: String) -> some View {
    CatalogEntryField(
      field: field, title: title, text: text, prompt: prompt, problem: model.issue?.message(for: field), focus: focus, identifier: identifier, errorIdentifier: errorIdentifier)
  }

  private var advice: Text {
    switch model.s3.provider {
    case .amazon: Text("Use the keys of a user who can only read this catalog and list its bucket, never an administrator’s.", tableName: "Settings")
    case .cloudflare:
      Text(
        "On the same R2 page, create an API token with Object Read only, limited to this bucket. Cloudflare then shows an Access Key ID and a Secret Access Key: enter those two here, not the token value.",
        tableName: "Settings")
    case .google:
      Text(
        "Use an HMAC key of a service account that can only view this bucket. Create it in Cloud Storage’s settings, under Interoperability. A Firebase bucket works the same way.",
        tableName: "Settings")
    case .other: Text("Use keys that can only read and list this bucket.", tableName: "Settings")
    }
  }
}
