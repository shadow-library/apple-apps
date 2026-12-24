import FolioCore
import Foundation
import ShadowAppShell
import Synchronization
import Testing

@testable import Folio

@Suite("Title and summary", TestTimeLimit.quick)
@MainActor
struct PageFieldTests {
  private let window = FolioWindowModel()
  private let unsaved = UnsavedWork()
  private let store = Store()

  private func field(retryPause: Duration = .milliseconds(20)) -> Folio.PageField {
    Folio.PageField("Rename", window: window, unsaved: unsaved, retryPause: retryPause) { [store] in try store.write($0) }
  }

  private func until(_ isTrue: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(20)
    while !isTrue() {
      try #require(ContinuousClock.now < end, "It did not happen in time.")
      try await Task.sleep(for: .milliseconds(5))
    }
  }

  @Test func shouldTryAgainUntilTheWordsAreStored() async throws {
    let field = field()
    store.fail(3, .store)
    field.type("Plan")
    field.endEditing()
    try await until { window.failure != nil }
    window.failure = nil
    try await until { store.words == "Plan" }
    #expect(window.failure == nil, "the same words are said to be unsaved once")
    try await until { !unsaved.hasWork }
  }

  @Test func shouldSaveWhatCouldNotBeSavedAfterItsPageWasLeft() async throws {
    var field: Folio.PageField? = field(retryPause: .seconds(3600))
    store.fail(1, .store)
    field?.type("Plan")
    await field?.flush()
    #expect(store.words == nil)
    field = nil
    #expect(unsaved.hasWork)
    await unsaved.flushAll()
    #expect(store.words == "Plan" && !unsaved.hasWork)
  }

  @Test func shouldGiveUpOnAPageThatIsGone() async throws {
    let field = field()
    store.fail(.max, .absent)
    field.type("Plan")
    await field.flush()
    #expect(window.failure != nil && !unsaved.hasWork)
  }
}

nonisolated private final class Store: Sendable {
  private let state = Mutex<(words: String?, failures: Int, error: FolioError)>((nil, 0, FolioError(.absent, "Nothing")))

  var words: String? { state.withLock { $0.words } }

  func fail(_ times: Int, _ reason: FolioError.Code) { state.withLock { $0 = ($0.words, times, FolioError(reason, "It failed")) } }

  func write(_ words: String) throws {
    try state.withLock { state in
      guard state.failures == 0 else {
        state.failures -= 1
        throw state.error
      }
      state.words = words
    }
  }
}
