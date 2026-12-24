import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowSyncRuntime

/// The attachments this device does not hold yet, and the download of all of them. It belongs to the open workspace, so it goes on while the owner does something else.
@MainActor
@Observable
final class FileDownloads {
  typealias Fetch = @Sendable (FileReference) async throws -> Void

  struct Progress: Equatable {
    let total: Int
    let totalBytes: Int
    var done = 0
    var bytes = 0

    var fraction: Double {
      if totalBytes > 0 { return min(Double(bytes) / Double(totalBytes), 1) }
      return total > 0 ? min(Double(done) / Double(total), 1) : 0
    }
  }

  enum Problem: Equatable {
    /// Sync is off or cannot reach the storage, so there is nowhere to ask.
    case unreachable
    /// No device has sent these files yet.
    case absent(Int)
    case failed(PresentedError)
  }

  /// Nil until it was looked up for the first time.
  private(set) var missing: [FileReference]?
  private(set) var progress: Progress?
  private(set) var problem: Problem?
  private(set) var failure: PresentedError?
  @ObservationIgnored private let find: @Sendable () async throws -> [FileReference]
  @ObservationIgnored private let fetch: Fetch
  @ObservationIgnored private var running: Task<Void, Never>?

  private static let atOnce = 3

  convenience init(workspace: FolioWorkspace, attachments: AttachmentStore) {
    self.init {
      try await WorkspaceHealth(workspace).missingFiles()
    } fetch: { [weak attachments] file in
      _ = try await attachments?.url(of: file)
    }
  }

  init(find: @escaping @Sendable () async throws -> [FileReference], fetch: @escaping Fetch) {
    self.find = find
    self.fetch = fetch
  }

  var isRunning: Bool { progress != nil }
  var missingBytes: Int { missing?.reduce(0) { $0 + $1.bytes } ?? 0 }

  /// Reads the whole workspace, so it is asked for only by a page that shows it.
  func look() async {
    guard !isRunning else { return }
    do {
      let found = try await find()
      guard !isRunning else { return }
      missing = found
      failure = nil
    } catch {
      guard !Task.isCancelled else { return }
      failure = FolioErrors.presented(error)
    }
  }

  func start() {
    guard running == nil, let files = missing, !files.isEmpty else { return }
    problem = nil
    progress = Progress(total: files.count, totalBytes: files.reduce(0) { $0 + $1.bytes })
    running = Task {
      await download(files)
      running = nil
      progress = nil
      if !Task.isCancelled { await look() }
    }
  }

  /// What has arrived stays. The files under way are given up.
  func stop() { running?.cancel() }

  private func download(_ files: [FileReference]) async {
    let fetch = fetch
    await withTaskGroup(of: (FileReference, (any Error)?).self) { group in
      var waiting = files[...]
      var absent = 0
      var failures = 0
      let next = { (group: inout TaskGroup<(FileReference, (any Error)?)>) in
        guard let file = waiting.popFirst() else { return }
        group.addTask {
          do {
            try await fetch(file)
            return (file, nil)
          } catch {
            return (file, error)
          }
        }
      }
      for _ in 0..<Self.atOnce { next(&group) }
      while let (file, error) = await group.next() {
        guard !Task.isCancelled else { break }
        if let error {
          switch error as? AttachmentError {
          case .syncOff, .syncUnavailable:
            problem = .unreachable
            group.cancelAll()
            return
          case .missing: absent += 1
          case .unreadable, nil:
            // One bad file must not keep the others away, and a storage that answers nothing must not be asked a thousand times.
            failures += 1
            problem = .failed(FolioErrors.presented(error))
            if failures == Self.atOnce {
              group.cancelAll()
              return
            }
          }
        } else {
          failures = 0
          progress?.done += 1
          progress?.bytes += file.bytes
          missing?.removeAll { $0.blob == file.blob }
        }
        next(&group)
      }
      if absent > 0, problem == nil { problem = .absent(absent) }
    }
  }
}
