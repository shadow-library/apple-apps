import ProjectDescription

public enum ProductModule: String, CaseIterable {
  case novelForgeCore = "NovelForgeCore"
  case accrueCore = "AccrueCore"
  case readerCore = "ReaderCore"
  case folioCore = "FolioCore"
}

extension TargetDependency {
  public static func product(_ module: ProductModule) -> TargetDependency {
    .external(name: module.rawValue)
  }
}
