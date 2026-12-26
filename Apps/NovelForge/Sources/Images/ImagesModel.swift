import Foundation
import NovelForgeCore
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class ImagesModel {
  private(set) var list = NovelImageList.empty
  private(set) var urls = [String: URL]()
  private(set) var isWorking = false
  private(set) var failure: PresentedError?
  @ObservationIgnored private let context: NovelContext

  init(context: NovelContext) {
    self.context = context
  }

  func observe() async {
    let store = context.store
    do {
      for try await next in store.observe(NovelImageList.self, context.novel) {
        list = next
        await resolve(next)
      }
    } catch is CancellationError {
      return
    } catch {
      failure = PresentedError(error)
    }
  }

  func attach(_ source: Data, in slot: ImageSlot) async {
    guard !isWorking else { return }
    isWorking = true
    defer { isWorking = false }
    do {
      let data = try await ImageEncoder.encode(source)
      try await NovelImages(store: context.store).put(data, in: slot, of: context.novel)
    } catch let error as ImageEncoderError {
      failure = ImageErrors.presented(error)
    } catch let error as ImageError {
      failure = ImageErrors.presented(error)
    } catch {
      failure = PresentedError(headline: ImageErrors.generic, detail: nil)
    }
  }

  func attach(contentsOf url: URL, in slot: ImageSlot) async {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else {
      failure = ImageErrors.presented(.unreadable)
      return
    }
    await attach(data, in: slot)
  }

  func setCaption(_ caption: String, of record: ImageRecord) async {
    let caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
    guard caption != record.caption ?? "" else { return }
    do {
      try await NovelImages(store: context.store).setCaption(caption.isEmpty ? nil : caption, of: record)
    } catch {
      failure = ImageErrors.presented(error)
    }
  }

  func removal(of record: ImageRecord) async -> ImageRemoval {
    guard let chapter = record.chapter else { return ImageRemoval(record: record, chapter: nil) }
    let locator = ChapterLocator(novel: context.novel, chapter: chapter)
    let content = try? await context.store.read { transaction in try ChapterContent.load(locator, in: transaction) }
    let text: String? =
      switch content?.body {
      case .final(let final): final.body
      case .draft(let draft): draft.editable.body
      case .missing, .unreadable, nil: nil
      }
    let isPlaced = text.map { ImageMarkup.images(in: $0).contains(record.image) } ?? false
    return ImageRemoval(record: record, chapter: isPlaced ? chapter : nil)
  }

  func remove(_ record: ImageRecord) async {
    do {
      try await NovelImages(store: context.store).remove(record)
    } catch {
      failure = ImageErrors.presented(error)
    }
  }

  func refuse(_ error: ImageEncoderError) { failure = ImageErrors.presented(error) }

  var prose: ProseImages { ProseImages(urls: urls, removed: list.removed) }

  func dismissFailure() { failure = nil }

  private func resolve(_ list: NovelImageList) async {
    guard let images = try? NovelImages(store: context.store) else { return }
    var found = [String: URL]()
    for record in list.images {
      if let url = await images.localURL(of: record) { found[record.image] = url }
    }
    urls = found
  }
}
