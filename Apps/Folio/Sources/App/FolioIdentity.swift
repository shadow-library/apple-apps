import ShadowAppShell

extension AppIdentity {
  nonisolated static let folio = AppIdentity(
    id: "com.shadow.apps.folio", displayName: "Shadow Folio", vaultNoun: "workspace", vaultTitle: "Workspace", exampleBucketName: "my-folio")
}
