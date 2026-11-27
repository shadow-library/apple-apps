import ProjectDescription

public enum Organization {
  public static let name = "Shadow Library"
  public static let appBundleIdPrefix = "com.shadow.apps"
  public static let libraryBundleIdPrefix = "com.shadow.library"
  public static let minimumOSVersion = "26.0"
  /// An app's `UITest` configuration runs as `<bundle id>.uitest`; `UITestBundle.suffix` in ShadowCore must match.
  public static let uiTestBundleIdSuffix = ".uitest"

  public static let developmentTeam = Environment.developmentTeam.getString(default: "")
}
