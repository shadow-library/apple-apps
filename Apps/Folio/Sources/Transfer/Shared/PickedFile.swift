import Foundation
import ShadowCore
import Synchronization

nonisolated enum PickedFileError: ShadowError, Equatable {
  case unavailable
  case noSpace

  var code: String {
    switch self {
    case .unavailable: "folio.transfer.file_unavailable"
    case .noSpace: "folio.transfer.no_space"
    }
  }

  var errorDescription: String? {
    switch self {
    case .unavailable: "The file could not be opened."
    case .noSpace: "There is no room for a copy of the file."
    }
  }
}

/// A file the owner picked or another app handed over, copied to where nothing can change or take it away while it is read.
nonisolated enum PickedFile {
  private static let coordination: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "com.shadow.apps.folio.transfer"
    queue.qualityOfService = .userInitiated
    return queue
  }()
  private static let piece = 4 * 1024 * 1024

  /// A file in iCloud Drive is downloaded first. On the same volume the copy takes no time and no space.
  @concurrent
  static func copy(_ url: URL, into folder: TransferFolder) async throws -> URL {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let target = folder.file(url.lastPathComponent)
    let reading = Reading()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
        reading.begin(url, on: coordination) { source, error in continuation.resume(with: Result { try duplicate(source, at: target, after: error, unless: reading) }) }
      }
    } onCancel: {
      reading.stop()
    }
  }

  private static func duplicate(_ source: URL, at target: URL, after error: (any Error)?, unless reading: Reading) throws -> URL {
    if reading.isStopped { throw CancellationError() }
    if error != nil { throw PickedFileError.unavailable }
    do {
      if isBeside(source, target) {
        try FileManager.default.copyItem(at: source, to: target)
      } else {
        try copyPieces(of: source, to: target, unless: reading)
      }
    } catch let error as CancellationError {
      throw error
    } catch {
      throw isFull(error) ? PickedFileError.noSpace : .unavailable
    }
    return target
  }

  private static func isBeside(_ source: URL, _ target: URL) -> Bool {
    let volume = { (url: URL) in try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.systemNumber] as? Int }
    guard let first = volume(source), let second = volume(target.deletingLastPathComponent()) else { return false }
    return first == second
  }

  /// From another volume the system’s copy cannot be stopped, and a backup may hold gigabytes.
  private static func copyPieces(of source: URL, to target: URL, unless reading: Reading) throws {
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    try Data().write(to: target)
    let output = try FileHandle(forWritingTo: target)
    defer { try? output.close() }
    while let data = try input.read(upToCount: piece), !data.isEmpty {
      if reading.isStopped { throw CancellationError() }
      try output.write(contentsOf: data)
    }
  }

  private static func isFull(_ error: any Error) -> Bool {
    let error = error as NSError
    if error.domain == NSCocoaErrorDomain, error.code == CocoaError.Code.fileWriteOutOfSpace.rawValue { return true }
    if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
    return (error.userInfo[NSUnderlyingErrorKey] as? any Error).map(isFull) ?? false
  }

  /// Waiting for iCloud Drive can take long, so the coordinator is kept to be told to stop.
  private final class Reading: Sendable {
    private struct State {
      var coordinator: NSFileCoordinator?
      var isStopped = false
    }

    private let state = Mutex(State())

    var isStopped: Bool { state.withLock { $0.isStopped } }

    func begin(_ url: URL, on queue: OperationQueue, _ accessor: @escaping @Sendable (URL, (any Error)?) -> Void) {
      let intent = NSFileAccessIntent.readingIntent(with: url, options: .withoutChanges)
      state.withLock { state in
        let coordinator = NSFileCoordinator()
        state.coordinator = coordinator
        coordinator.coordinate(with: [intent], queue: queue) { error in accessor(intent.url, error) }
      }
    }

    func stop() {
      state.withLock { state in
        state.isStopped = true
        state.coordinator?.cancel()
      }
    }
  }
}
