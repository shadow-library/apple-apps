import AccrueCore
import CoreTransferable
import Foundation
import Observation
import ShadowAppShell
import ShadowStore
import UniformTypeIdentifiers

/// The archive as a file to save or share.
nonisolated struct ExportArchiveFile: Transferable {
  let url: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: .zip) { SentTransferredFile($0.url) }
      .suggestedFileName { $0.url.lastPathComponent }
  }
}

@MainActor
@Observable
final class ExportModel {
  enum Stage: Equatable {
    case idle
    case preparing
    case ready(AccrueExportArchive)
    case failed(PresentedError)
  }

  private(set) var stage = Stage.idle
  private(set) var contents = VaultContents.Load.loading
  private(set) var saveFailure: PresentedError?
  var isSaving = false
  private var isShown = true

  private let store: VaultStore
  private let now: @Sendable () -> Date
  private let exports: AccrueExports
  private let appVersion: String

  init(context: AccrueScreenContext, exports: AccrueExports = .live, appVersion: String = SettingsCopy.version()) {
    store = context.store
    now = context.clock.now
    self.exports = exports
    self.appVersion = appVersion
  }

  func load() async {
    do {
      contents = .loaded(try await VaultContents.read(store))
    } catch {
      contents = .failed
    }
  }

  func prepare() async {
    guard stage != .preparing else { return }
    stage = .preparing
    saveFailure = nil
    do {
      stage = .ready(try await AccrueExporter.archive(of: store, at: now(), appVersion: appVersion, into: exports))
    } catch {
      stage = .failed(DataCopy.exportFailure(error))
    }
    if !isShown { clear() }
  }

  var file: ExportArchiveFile? {
    guard case .ready(let archive) = stage else { return nil }
    return ExportArchiveFile(url: archive.url)
  }

  func saved(_ result: Result<URL, any Error>) {
    guard case .failure(let error) = result else {
      saveFailure = nil
      return
    }
    saveFailure = DataCopy.saveFailure(error)
  }

  /// "Clear": the archive waiting here is removed; one already saved or shared stays where it went.
  func clear() {
    guard stage != .preparing else { return }
    try? exports.clear()
    stage = .idle
    saveFailure = nil
  }

  func appeared() {
    isShown = true
  }

  /// Leaving the screen removes the waiting archive, as clearing does; one still being prepared is removed when it is done.
  func disappeared() {
    isShown = false
    clear()
  }
}
