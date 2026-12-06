import ProjectDescription

public enum ProductModule: String, CaseIterable {
  case novelForgeCore = "NovelForgeCore"
  case memoirCore = "MemoirCore"
  case readerCore = "ReaderCore"
}

extension TargetDependency {
  public static func product(_ module: ProductModule) -> TargetDependency {
    .external(name: module.rawValue)
  }
}
