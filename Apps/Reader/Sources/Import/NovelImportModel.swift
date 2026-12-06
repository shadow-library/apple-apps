import Foundation
import Observation
import ReaderCore
import ShadowAppShell

nonisolated struct ImportReview: Equatable, Identifiable {
  let id = UUID()
  let preview: ImportPreview
  let firstTag: String?

  var novel: NovelID { preview.novel }
  var isUpdate: Bool { preview.isUpdate }
  var canApply: Bool { preview.hasChanges }
  var coverRequest: CoverRequest { CoverRequest(novel: preview.novel, title: preview.title, author: preview.author, firstTag: firstTag, revision: preview.revision) }

  var warnings: [ImportWarning] { preview.warnings.filter { $0 != .usesNumberIdentity } }
}

/// A file opened while another is being read or applied is refused; one opened during a review replaces it.
@Observable
final class NovelImportModel {
  enum Phase: Equatable {
    case idle
    case reading
    case review(ImportReview)
    case applying(ImportReview)
  }

  private(set) var phase = Phase.idle
  var failure: PresentedError?
  var isChoosing = false
  @ObservationIgnored private(set) var sideEffectsRun: Task<Void, Never>?
  @ObservationIgnored private var package: ReadingPackage?
  @ObservationIgnored private let importer: any NovelImporting
  @ObservationIgnored private let sideEffects: any ImportSideEffects

  init(importer: any NovelImporting, sideEffects: any ImportSideEffects = NoImportSideEffects()) {
    self.importer = importer
    self.sideEffects = sideEffects
  }

  var review: ImportReview? {
    switch phase {
    case .review(let review), .applying(let review): review
    case .idle, .reading: nil
    }
  }

  var isBusy: Bool {
    switch phase {
    case .reading, .applying: true
    case .idle, .review: false
    }
  }

  func choose() {
    guard !isBusy else { return }
    isChoosing = true
  }

  func open(url: URL) async {
    guard !isBusy else {
      failure = ImportErrors.presented(ImportFileError.busy)
      return
    }
    discard()
    phase = .reading
    do {
      let package = try await importer.read(url)
      let preview = try await importer.preview(package)
      self.package = package
      phase = .review(ImportReview(preview: preview, firstTag: package.tags.first))
    } catch {
      phase = .idle
      failure = ImportErrors.presented(error)
    }
  }

  func confirm() async -> NovelID? {
    guard case .review(let review) = phase, review.canApply, let package else { return nil }
    phase = .applying(review)
    do {
      let outcome = try await importer.apply(package, preview: review.preview)
      discard()
      let sideEffects = sideEffects
      sideEffectsRun = Task { await sideEffects.didImport(outcome) }
      return outcome.novel
    } catch {
      discard()
      failure = ImportErrors.presented(error)
      return nil
    }
  }

  func cancel() {
    guard case .review = phase else { return }
    discard()
  }

  func dismissFailure() { failure = nil }

  private func discard() {
    package = nil
    phase = .idle
  }
}
