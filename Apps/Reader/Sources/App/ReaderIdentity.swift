import ShadowAppShell

extension AppIdentity {
  nonisolated static let reader = AppIdentity(
    id: "com.shadow.apps.reader", displayName: "Shadow Reader", vaultNoun: "library", vaultTitle: "Library", exampleBucketName: "my-reader")
}
