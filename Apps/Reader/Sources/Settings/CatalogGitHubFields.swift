import ShadowDesignSystem
import SwiftUI

struct CatalogGitHubFields: View {
  @Bindable var model: AddCatalogModel
  let focus: FocusState<CatalogField?>.Binding

  var body: some View {
    SettingsNote(
      Text("Paste the address of the repository, or of a folder in it, into Owner or Repository and the other fields fill in.", tableName: "Settings"),
      identifier: SettingsAccessibilityID.addRepositoryAdvice)
    entry(
      .owner, title: Text("Owner", tableName: "Settings"), text: $model.gitHub.owner, prompt: "your-name", identifier: SettingsAccessibilityID.addOwner,
      errorIdentifier: SettingsAccessibilityID.addOwnerError
    )
    .onChange(of: focus.wrappedValue) { left, _ in
      if left == .owner || left == .repository { model.gitHub = model.gitHub.spread }
    }
    entry(
      .repository, title: Text("Repository", tableName: "Settings"), text: $model.gitHub.repository,
      prompt: String(localized: "my-novels, or its whole address", table: "Settings"), identifier: SettingsAccessibilityID.addRepository,
      errorIdentifier: SettingsAccessibilityID.addRepositoryError)
    entry(
      .branch, title: Text("Branch", tableName: "Settings"), text: $model.gitHub.branch, prompt: "main", identifier: SettingsAccessibilityID.addBranch,
      errorIdentifier: SettingsAccessibilityID.addBranchError)
    entry(
      .folder, title: Text("Folder in the repository (optional)", tableName: "Settings"), text: $model.gitHub.folder, prompt: "library",
      identifier: SettingsAccessibilityID.addFolder, errorIdentifier: SettingsAccessibilityID.addFolderError)
    VStack(alignment: .leading, spacing: Spacing.space1) {
      entry(
        .token, title: Text("Access token", tableName: "Settings"), text: $model.gitHub.token, prompt: "github_pat_…", identifier: SettingsAccessibilityID.addToken,
        errorIdentifier: SettingsAccessibilityID.addTokenError)
      SettingsNote(
        Text("Use a fine-grained token that covers only this repository, with Contents set to Read-only and an expiration date.", tableName: "Settings"),
        identifier: SettingsAccessibilityID.addTokenAdvice)
    }
  }

  private func entry(_ field: CatalogField, title: Text, text: Binding<String>, prompt: String, identifier: String, errorIdentifier: String) -> some View {
    CatalogEntryField(
      field: field, title: title, text: text, prompt: prompt, problem: model.issue?.message(for: field), focus: focus, identifier: identifier, errorIdentifier: errorIdentifier)
  }
}
