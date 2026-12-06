import Foundation
import ReaderCore

@MainActor
final class RenderCache {
  static let capacity = 8

  private struct Key: Hashable {
    let chapter: ChapterID
    let sha256: ContentDigest
    let style: ChapterStyle
  }

  private var entries: [Key: RenderedChapter] = [:]
  private var order: [Key] = []
  private(set) var builds = 0

  func cached(_ source: ChapterSource, style: ChapterStyle) -> RenderedChapter? {
    entries[Key(chapter: source.chapter, sha256: source.sha256, style: style)]
  }

  func rendered(_ source: ChapterSource, style: ChapterStyle) async -> RenderedChapter? {
    let key = Key(chapter: source.chapter, sha256: source.sha256, style: style)
    if let rendered = entries[key] { return rendered }
    builds += 1
    let task = Task.detached(priority: .userInitiated) { ChapterTextBuilder.build(source, style: style) { Task.isCancelled } }
    guard let rendered = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() }) else { return nil }
    ChapterTextBuilder.labelImages(in: rendered.text)
    if entries.updateValue(rendered, forKey: key) == nil { order.append(key) }
    while order.count > Self.capacity { entries[order.removeFirst()] = nil }
    return rendered
  }
}

@MainActor
final class PaginationCache {
  static let capacity = 24

  private var entries: [PageKey: ChapterPages] = [:]
  private var order: [PageKey] = []

  func cached(_ key: PageKey) -> ChapterPages? {
    entries[key]
  }

  func pages(for rendered: RenderedChapter, key: PageKey) async -> ChapterPages? {
    if let pages = entries[key] { return pages }
    let task = Task.detached(priority: .userInitiated) { ChapterPaginator.paginate(rendered.text, pageSize: key.size) { Task.isCancelled } }
    guard let pages = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() }) else { return nil }
    if entries.updateValue(pages, forKey: key) == nil { order.append(key) }
    while order.count > Self.capacity { entries[order.removeFirst()] = nil }
    return pages
  }
}
