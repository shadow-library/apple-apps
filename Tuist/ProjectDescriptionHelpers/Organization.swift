import ProjectDescription

public enum Organization {
  public static let name = "Shadow Library"
  public static let appBundleIdPrefix = "com.shadow.apps"
  public static let libraryBundleIdPrefix = "com.shadow.library"
  public static let minimumOSVersion = "26.0"
  /// What replaces the leading `com` of an app's ids per configuration; `UITestBundle` in ShadowCore must match.
  public static let releaseIdPrefix = "com"
  public static let debugIdPrefix = "dev"
  public static let uiTestIdPrefix = "test"

  public static let developmentTeam = Environment.developmentTeam.getString(default: "")
}
