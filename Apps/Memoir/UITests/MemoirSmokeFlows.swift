import ShadowUITesting
import XCTest

nonisolated final class MemoirSmokeFlows: XCTestCase {
  /// The launch screen's identifiers arrive with the area tasks, so this step checks none of them.
  private static var launch: Flow {
    Flow(
      id: "memoir.smoke.launch", title: "Memoir launches", app: "Memoir", tags: ["smoke"], coverageExemptions: [.descendants(of: .application)],
      steps: [
        Step("Launch", expected: "Memoir opens its first window on its first screen.", audit: .skip) { context in
          let timeout = FlowContext.defaultTimeout
          guard context.app.windows.firstMatch.waitForExistence(timeout: timeout) else {
            throw MemoirSmokeFailure(description: "Memoir showed no window within \(Int(timeout)) seconds")
          }
        }
      ])
  }

  @MainActor
  func testShouldLaunch() throws {
    try Self.launch.run(in: self)
  }
}

private struct MemoirSmokeFailure: Error, CustomStringConvertible {
  let description: String
}
