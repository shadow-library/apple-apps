import Foundation
import ShadowTestSupport
import Testing

@testable import ShadowAppShell

@MainActor
@Suite("Unsaved work", TestTimeLimit.quick)
struct UnsavedWorkTests {
  private let unsaved = UnsavedWork()

  @Test("should wait for the writes under way, those a flush begins included, before the app stops")
  func shouldFinishTheWrites() async {
    var done: [String] = []
    unsaved.hold(
      Task {
        await Task.yield()
        done.append("under way")
      })
    let token = unsaved.register {
      unsaved.hold(
        Task {
          await Task.yield()
          done.append("begun by a flush")
        })
      done.append("flushed")
    }
    #expect(unsaved.hasWork)
    await unsaved.finishAll(within: .seconds(30))
    #expect(Set(done) == ["under way", "begun by a flush", "flushed"])
    unsaved.unregister(token)
    #expect(!unsaved.hasWork)
  }

  @Test("should flush only once the writes a flush begins have ended, also from within a write")
  func shouldFinishWhatAFlushBegins() async {
    var done: [String] = []
    let token = unsaved.register {
      unsaved.hold(
        Task {
          for _ in 0..<5 { await Task.yield() }
          done.append("begun by a flush")
        })
    }
    defer { unsaved.unregister(token) }
    let backup = Task {
      await unsaved.flushAll(within: .seconds(30))
      done.append("backup")
    }
    unsaved.hold(backup)
    await backup.value
    #expect(done == ["begun by a flush", "backup"])
  }

  @Test("should stop waiting for a write that does not end")
  func shouldNotWaitForever() async {
    let endless = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) } }
    unsaved.hold(endless)
    await unsaved.finishAll(within: .milliseconds(20))
    #expect(unsaved.hasWork)
    endless.cancel()
  }
}
