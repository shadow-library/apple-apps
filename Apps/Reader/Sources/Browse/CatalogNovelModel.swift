import Foundation
import Observation
import ReaderCore
import ShadowAppShell

@Observable
final class CatalogNovelModel {
  let source: UUID
  let novel: NovelID
  let detail = ReadObserver<NovelDetail?>()
  private(set) var entry = Loadable<ShardEntry?>.loading
  private(set) var summary: CatalogSourceSummary?
  private(set) var contact: String?
  private(set) var downloadBytes: Int?
  private(set) var activity: UpdateActivity?
  private(set) var isFollowing = false
  private(set) var downloadFailure: PresentedError?
  private(set) var addedButNotDownloaded = false
  var failure: PresentedError?
  var reporting: CatalogReportLink?
  @ObservationIgnored let context: BrowseContext
  private var download: Task<Void, Never>?

  init(source: UUID, novel: NovelID, context: BrowseContext) {
    self.source = source
    self.novel = novel
    self.context = context
  }

  var item: LibraryItem? { detail.state.value??.item }
  var isInLibrary: Bool { item != nil }
  var isOnDevice: Bool { item?.isOnDevice == true }
  var isFollowed: Bool { item?.work.followed == true }
  var isDownloading: Bool { download != nil }

  /// A novel that is not followed is never checked for updates, so its page is where a newer revision is offered.
  var hasNewerRevision: Bool {
    guard let item, item.isOnDevice, item.work.source?.source == source, case .loaded(let entry?) = entry else { return false }
    return item.work.revision != entry.revision
  }

  var coverRequest: CoverRequest? {
    if let item { return CoverRequest(item: item) }
    guard case .loaded(let entry?) = entry else { return nil }
    return CoverRequest(novel: entry.id, title: entry.title, author: entry.author, firstTag: entry.tags.first, revision: entry.revision, isOnDevice: false)
  }

  var reportLink: CatalogReportLink? {
    guard let contact, let summary, case .loaded(let entry?) = entry else { return nil }
    return CatalogReportLink.make(contact: contact, novel: novel, title: entry.title, catalog: summary.url)
  }

  func observe() async {
    let (reads, novel) = (context.library.reads, novel)
    await detail.run { reads.observeDetail(of: novel) }
  }

  func load() async {
    do {
      let found = try await context.catalog.entry(novel, source: source)
      summary = try await context.catalog.sources().first { $0.id == source }
      contact = try? await context.catalog.index(of: source)?.contact
      entry = .loaded(found)
    } catch {
      entry = .failed(CatalogErrors.presented(error))
    }
  }

  /// Sized from the manifest rather than `UpdateEngine.update(for:)`, which would record a plan for a novel the owner never asked for.
  func measureDownload() async {
    guard !isOnDevice, downloadBytes == nil, case .loaded(let entry?) = entry, let summary else { return }
    guard await context.conditions.current().isOnline else { return }
    guard let manifest = try? await context.catalog.manifest(of: entry, source: summary) else { return }
    downloadBytes = manifest.chapters.reduce(0) { $0 + $1.bytes } + manifest.images.reduce(0) { $0 + ($1.bytes ?? 0) }
  }

  func toggleFollow() async {
    guard case .loaded(let entry?) = entry, !isFollowing else { return }
    isFollowing = true
    defer { isFollowing = false }
    do {
      if isFollowed {
        try await context.library.writes.follow(novel, false)
        await UpdateUnfollow.forget(novel, in: context.updates)
      } else {
        let isOnDevice = isOnDevice
        try await context.updates.follow(entry, from: source)
        if isOnDevice { _ = try? await context.updates.check(sources: [source]) }
      }
    } catch {
      failure = UpdateErrors.presented(error)
    }
  }

  func readFirstChapter(open: @escaping (NovelID, ReadingAnchor?) -> Void) async {
    guard isOnDevice else { return startDownload(thenOpen: open) }
    open(novel, await firstChapter())
  }

  func startDownload(thenOpen open: ((NovelID, ReadingAnchor?) -> Void)? = nil) {
    guard case .loaded(let entry?) = entry, download == nil else { return }
    downloadFailure = nil
    addedButNotDownloaded = false
    activity = .preparing
    let (fetcher, source) = (context.fetcher, source)
    download = Task {
      let (events, sink) = AsyncStream<UpdateProgress>.makeStream()
      let progress = Task { for await event in events { record(event) } }
      var added = false
      var downloaded = false
      do {
        added = try await fetcher.add(entry, from: source)
        _ = try await fetcher.download(entry.id, from: source) { sink.yield($0) }
        downloaded = true
        await load()
      } catch {
        if !CatalogErrors.isCancellation(error) { downloadFailure = UpdateErrors.presented(error) }
        addedButNotDownloaded = added
      }
      sink.finish()
      await progress.value
      activity = nil
      download = nil
      if downloaded, let open { open(entry.id, await firstChapter()) }
    }
  }

  func cancelDownload() {
    download?.cancel()
  }

  func settle() async {
    await download?.value
  }

  private func firstChapter() async -> ReadingAnchor? {
    guard let chapter = try? await ContentReads(stores: context.catalog.stores).listing(of: novel).chapters.first(where: \.isInSource) else { return nil }
    return ReadingAnchor(chapter: chapter.record.chapter, fraction: .start, paragraphIndex: 0, paragraphHash: nil)
  }

  private func record(_ event: UpdateProgress) {
    switch event {
    case .started: activity = .preparing
    case .downloading(_, let received, let total): activity = .downloading(received: received, total: total)
    case .applying: activity = .applying
    case .applied, .failed: break
    }
  }
}
