import Observation
import Testing

/// Waits for `condition` over the observable state it reads, checking again on each change rather than on a timer; the deadline only ends a wait that
/// never gets there. A condition must read observable state, or nothing wakes it.
@MainActor
enum ObservedWait {
  static let deadline = Duration.seconds(120)

  static func until(
    _ what: String, within deadline: Duration = deadline, sourceLocation: SourceLocation = #_sourceLocation, _ condition: @escaping @MainActor () -> Bool
  ) async {
    let watching = Task { @MainActor in
      for await holds in Observations(condition) where holds { return true }
      return false
    }
    let deadline = Task {
      try? await Task.sleep(for: deadline)
      watching.cancel()
    }
    let met = await watching.value
    deadline.cancel()
    if !met { Issue.record("timed out waiting: \(what)", sourceLocation: sourceLocation) }
  }
}
