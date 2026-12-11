import ShadowDesignSystem
import SwiftUI

struct CatalogGitHubFields: View {
  @Bindable var model: AddCatalogModel
  let focus: FocusState<CatalogField?>.Binding

  var body: some View {
    entry(
      .owner, title: Text("Owner", tableName: "Settings"), text: $model.gitHub.owner, identifier: SettingsAccessibilityID.addOwner,
      errorIdentifier: SettingsAccessibilityID.addOwnerError
    )
    .onChange(of: focus.wrappedValue) { left, _ in
      if left == .owner || left == .repository { model.gitHub = model.gitHub.spread }
    }
    entry(
      .repository, title: Text("Repository", tableName: "Settings"), text: $model.gitHub.repository, prompt: Text("Name or address", tableName: "Settings"),
      identifier: SettingsAccessibilityID.addRepository, errorIdentifier: SettingsAccessibilityID.addRepositoryError)
    entry(
      .branch, title: Text("Branch", tableName: "Settings"), text: $model.gitHub.branch, identifier: SettingsAccessibilityID.addBranch,
      errorIdentifier: SettingsAccessibilityID.addBranchError)
    entry(
      .folder, title: Text("Folder in the repository (optional)", tableName: "Settings"), text: $model.gitHub.folder, identifier: SettingsAccessibilityID.addFolder,
      errorIdentifier: SettingsAccessibilityID.addFolderError)
    entry(
      .token, title: Text("Access token", tableName: "Settings"), text: $model.gitHub.token, isSecret: true, identifier: SettingsAccessibilityID.addToken,
      errorIdentifier: SettingsAccessibilityID.addTokenError)
    Text("Use a fine-grained token that covers only this repository, with Contents set to Read-only and an expiration date.", tableName: "Settings")
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      .accessibilityIdentifier(SettingsAccessibilityID.addTokenAdvice)
  }

  private func entry(
    _ field: CatalogField, title: Text, text: Binding<String>, prompt: Text? = nil, isSecret: Bool = false, identifier: String, errorIdentifier: String
  ) -> some View {
    CatalogEntryField(
      field: field, title: title, text: text, prompt: prompt, isSecret: isSecret, problem: model.issue?.message(for: field), focus: focus, identifier: identifier,
      errorIdentifier: errorIdentifier)
  }
}
