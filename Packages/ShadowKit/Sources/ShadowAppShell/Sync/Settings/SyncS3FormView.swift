import ShadowCore
import ShadowDesignSystem
import ShadowSyncS3
import SwiftUI

struct SyncS3FormView: View {
  @Environment(\.appIdentity) private var app
  let model: SyncConnectModel

  var body: some View {
    @Bindable var model = model
    VStack(alignment: .leading, spacing: Spacing.space3) {
      field(.endpoint, title: Text("Endpoint", tableName: "SyncSettings", bundle: .module), text: $model.s3.endpoint, prompt: Text(verbatim: "https://s3.eu-west-1.amazonaws.com"))
      field(.region, title: Text("Region", tableName: "SyncSettings", bundle: .module), text: $model.s3.region, prompt: Text(verbatim: "eu-west-1"))
      field(
        .bucket, title: Text("Bucket", tableName: "SyncSettings", bundle: .module), text: $model.s3.bucket, prompt: Text(verbatim: app.exampleBucketName))
      field(
        .keyPrefix, title: Text("Folder in the bucket (optional)", tableName: "SyncSettings", bundle: .module), text: $model.s3.keyPrefix,
        prompt: Text("None", tableName: "SyncSettings", bundle: .module))
      Picker(selection: $model.s3.addressing) {
        Text("Virtual-hosted", tableName: "SyncSettings", bundle: .module).tag(S3Configuration.AddressingStyle.virtualHosted)
        Text("Path-style", tableName: "SyncSettings", bundle: .module).tag(S3Configuration.AddressingStyle.path)
      } label: {
        Text("Addressing", tableName: "SyncSettings", bundle: .module)
      }
      .pickerStyle(.segmented)
      .shellID(.syncS3Addressing)
      field(.credentials, title: Text("Access key ID", tableName: "SyncSettings", bundle: .module), text: $model.s3.accessKeyID, prompt: nil, showsIssue: false)
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text("Secret access key", tableName: "SyncSettings", bundle: .module).shadowFont(.subheadline)
        SecureField(
          text: edited($model.s3.secretAccessKey), prompt: Text("Secret access key", tableName: "SyncSettings", bundle: .module).shadowPrompt()
        ) {
          Text("Secret access key", tableName: "SyncSettings", bundle: .module)
        }
        .shadowField(identifier: ShellAccessibilityID.syncS3Secret.id)
        .textContentType(.password)
        .autocorrectionDisabled()
        .onSubmit { Task { await model.submitS3() } }
        if let issue = model.s3Issue, issue.field == .credentials { ShadowValidationMessage(Text(verbatim: issue.message), identifier: ShellAccessibilityID.syncS3SecretIssue.id) }
      }
      Text(
        "The keys need permission to list, read, write and delete in the bucket. They are kept in your keychain, which shares them with your other devices, and never in the \(app.vaultNoun).",
        tableName: "SyncSettings", bundle: .module
      )
      .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      HStack {
        Spacer(minLength: Spacing.space3)
        Button {
          Task { await model.submitS3() }
        } label: {
          Text("Check and Continue", tableName: "SyncSettings", bundle: .module)
        }
        .buttonStyle(.shadowFilled)
        .disabled(!model.s3.isComplete)
        .shellID(.syncS3Submit)
      }
    }
  }

  private func field(_ field: SyncS3Form.Field, title: Text, text: Binding<String>, prompt: Text?, showsIssue: Bool = true) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      title.shadowFont(.subheadline)
      TextField(text: edited(text), prompt: (prompt ?? title).shadowPrompt()) { title }
        .shadowField(identifier: ShellAccessibilityID.syncS3Field.row(field.rawValue))
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
          .keyboardType(field == .endpoint ? .URL : .asciiCapable)
        #endif
      if showsIssue, let issue = model.s3Issue, issue.field == field {
        ShadowValidationMessage(Text(verbatim: issue.message), identifier: ShellAccessibilityID.syncS3FieldIssue.row(field.rawValue))
      }
    }
  }

  private func edited(_ text: Binding<String>) -> Binding<String> {
    Binding(
      get: { text.wrappedValue },
      set: {
        text.wrappedValue = $0
        model.s3Edited()
      })
  }
}
