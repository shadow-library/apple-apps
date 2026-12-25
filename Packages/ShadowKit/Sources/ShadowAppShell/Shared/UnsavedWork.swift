import Foundation
import Observation

#if canImport(UIKit)
  import UIKit
#endif

@MainActor
@Observable
public final class UnsavedWork {
  public typealias Flush = @MainActor () async -> Void

  public static let shared = UnsavedWork()

  private var flushes: [UUID: Flush] = [:]
  private var writes: [UUID: Task<Void, Never>] = [:]

  public init() {}

  public var hasWork: Bool { !flushes.isEmpty || !writes.isEmpty }

  public func register(_ flush: @escaping Flush) -> UUID {
    let token = UUID()
    flushes[token] = flush
    return token
  }

  public func unregister(_ token: UUID) {
    flushes[token] = nil
  }

  /// Keeps the app from stopping before a write that has begun has come to its end.
  public func hold(_ write: Task<Void, Never>) {
    let token = UUID()
    writes[token] = write
    Task {
      await write.value
      writes[token] = nil
    }
  }

  /// Also waits for the writes that the flushes began, so that what is read afterwards has them.
  public func flushAll() async {
    let underWay = Set(writes.keys)
    for flush in Array(flushes.values) { await flush() }
    for (token, write) in writes where !underWay.contains(token) { await write.value }
  }

  public func flushAll(within timeout: Duration) async { await Self.wait(within: timeout) { await self.flushAll() } }

  /// Before the app stops: also waits for the writes under way, those a flush began included. A held write must not call this, or it would wait for itself.
  public func finishAll(within timeout: Duration) async {
    await Self.wait(within: timeout) {
      await self.flushAll()
      while let (token, write) = self.writes.first {
        await write.value
        self.writes[token] = nil
      }
    }
  }

  private static func wait(within timeout: Duration, for work: @escaping Flush) async {
    await withCheckedContinuation { continuation in
      var finished = false
      let finish: @MainActor () -> Void = {
        guard !finished else { return }
        finished = true
        continuation.resume()
      }
      Task { @MainActor in
        await work()
        finish()
      }
      Task { @MainActor in
        try? await Task.sleep(for: timeout)
        finish()
      }
    }
  }

  public func flushBeforeSuspending() async {
    #if canImport(UIKit) && !os(watchOS)
      let application = UIApplication.shared
      var identifier = UIBackgroundTaskIdentifier.invalid
      identifier = application.beginBackgroundTask(withName: "flush-unsaved-work") { application.endBackgroundTask(identifier) }
      await finishAll(within: .seconds(20))
      if identifier != .invalid { application.endBackgroundTask(identifier) }
    #else
      await finishAll(within: .seconds(5))
    #endif
  }
}
