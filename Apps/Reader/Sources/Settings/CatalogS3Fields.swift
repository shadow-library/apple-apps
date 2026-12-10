import ReaderCore
import ShadowDesignSystem
import ShadowSyncS3
import SwiftUI

struct CatalogS3Fields: View {
  @Bindable var model: AddCatalogModel
  let focus: FocusState<CatalogField?>.Binding

  var body: some View {
    SettingsField(label: Text("Provider", tableName: "Settings")) {
      Picker(selection: $model.s3.provider) {
        ForEach(CatalogS3Form.Provider.allCases, id: \.self) { provider in
          title(provider).tag(provider).accessibilityIdentifier(SettingsAccessibilityID.addProviderOption(provider.rawValue))
        }
      } label: {
        Text("Provider", tableName: "Settings")
      }
      .pickerStyle(.menu)
      .labelsHidden()
      .accessibilityIdentifier(SettingsAccessibilityID.addProvider)
    }
    switch model.s3.provider {
    case .amazon: region
    case .cloudflare:
      entry(
        .account, title: Text("Account ID", tableName: "Settings"), text: $model.s3.account, identifier: SettingsAccessibilityID.addAccount,
        errorIdentifier: SettingsAccessibilityID.addAccountError)
      jurisdiction
    case .google: EmptyView()
    case .other:
      entry(
        .endpoint, title: Text("Endpoint", tableName: "Settings"), text: $model.s3.endpoint, prompt: Text(verbatim: "https://s3.example.com"),
        identifier: SettingsAccessibilityID.addEndpoint, errorIdentifier: SettingsAccessibilityID.addEndpointError)
      region
    }
    entry(
      .bucket, title: Text("Bucket", tableName: "Settings"), text: $model.s3.bucket, identifier: SettingsAccessibilityID.addBucket,
      errorIdentifier: SettingsAccessibilityID.addBucketError)
    if model.s3.provider == .other { addressing }
    entry(
      .folder, title: Text("Folder in the bucket (optional)", tableName: "Settings"), text: $model.s3.folder, identifier: SettingsAccessibilityID.addFolder,
      errorIdentifier: SettingsAccessibilityID.addFolderError)
    CatalogKeyFields(
      keys: $model.s3.keys, isCloudflare: model.s3.provider == .cloudflare, issue: model.issue, focus: focus,
      identifiers: CatalogKeyFields.Identifiers(
        accessKeyID: SettingsAccessibilityID.addKeyID, accessKeyIDError: SettingsAccessibilityID.addKeyIDError, accessKeyIDHint: SettingsAccessibilityID.addKeyIDHint,
        secretAccessKey: SettingsAccessibilityID.addSecret, secretAccessKeyError: SettingsAccessibilityID.addSecretError))
    advice
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      .accessibilityIdentifier(SettingsAccessibilityID.addKeyAdvice)
  }

  private var region: some View {
    entry(
      .region, title: Text("Region", tableName: "Settings"), text: $model.s3.region, prompt: Text(verbatim: "eu-west-1"), identifier: SettingsAccessibilityID.addRegion,
      errorIdentifier: SettingsAccessibilityID.addRegionError)
  }

  private var jurisdiction: some View {
    SettingsField(label: Text("Jurisdiction", tableName: "Settings")) {
      Picker(selection: $model.s3.jurisdiction) {
        ForEach(S3CatalogLocation.Jurisdiction.allCases, id: \.self) { jurisdiction in
          title(jurisdiction).tag(jurisdiction).accessibilityIdentifier(SettingsAccessibilityID.addJurisdictionOption(jurisdiction.rawValue))
        }
      } label: {
        Text("Jurisdiction", tableName: "Settings")
      }
      .pickerStyle(.menu)
      .labelsHidden()
      .accessibilityIdentifier(SettingsAccessibilityID.addJurisdiction)
    }
  }

  private var addressing: some View {
    SettingsField(label: Text("Addressing", tableName: "Settings")) {
      Picker(selection: $model.s3.addressing) {
        Text("Path-style", tableName: "Settings").tag(S3Configuration.AddressingStyle.path)
          .accessibilityIdentifier(SettingsAccessibilityID.addAddressingOption("path"))
        Text("Virtual-hosted", tableName: "Settings").tag(S3Configuration.AddressingStyle.virtualHosted)
          .accessibilityIdentifier(SettingsAccessibilityID.addAddressingOption("virtual-hosted"))
      } label: {
        Text("Addressing", tableName: "Settings")
      }
      .catalogSegments()
      .accessibilityIdentifier(SettingsAccessibilityID.addAddressing)
    }
  }

  private func entry(_ field: CatalogField, title: Text, text: Binding<String>, prompt: Text? = nil, identifier: String, errorIdentifier: String) -> some View {
    CatalogEntryField(
      field: field, title: title, text: text, prompt: prompt, problem: model.issue?.message(for: field), focus: focus, identifier: identifier, errorIdentifier: errorIdentifier)
  }

  private func title(_ provider: CatalogS3Form.Provider) -> Text {
    switch provider {
    case .amazon: Text("Amazon S3", tableName: "Settings")
    case .cloudflare: Text("Cloudflare R2", tableName: "Settings")
    case .google: Text("Google Cloud or Firebase", tableName: "Settings")
    case .other: Text("Other", tableName: "Settings")
    }
  }

  private func title(_ jurisdiction: S3CatalogLocation.Jurisdiction) -> Text {
    switch jurisdiction {
    case .automatic: Text("None", tableName: "Settings")
    case .eu: Text("European Union", tableName: "Settings")
    case .us: Text("United States", tableName: "Settings")
    case .fedramp: Text("FedRAMP", tableName: "Settings")
    }
  }

  private var advice: Text {
    switch model.s3.provider {
    case .amazon: Text("Use the keys of a user who can only read this catalog and list its bucket, never an administrator’s.", tableName: "Settings")
    case .cloudflare: Text("Use an R2 API token with Object Read only, limited to this bucket. Its jurisdiction is the one the bucket was created with.", tableName: "Settings")
    case .google:
      Text(
        "Use an HMAC key of a service account that can only view this bucket. Create it in Cloud Storage’s settings, under Interoperability. A Firebase bucket works the same way.",
        tableName: "Settings")
    case .other: Text("Use keys that can only read and list this bucket.", tableName: "Settings")
    }
  }
}
