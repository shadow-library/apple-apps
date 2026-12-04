import Foundation

/// A step's audit: the flow's policy, or its own, since an audit costs about five seconds a screen.
public enum StepAudit: String, Sendable {
  case inherit
  case skip
  case report
  case fail
}

/// `.app` is the whole screen on the phone and the first window on the Mac; a Mac popover or menu is a window of its own, so such a step names it.
public enum StepScreenshot: Sendable, Equatable {
  case app
  case window(String)
  case element(String)

  /// A whole screen or window is never one colour once drawn; an element may be.
  var showsWindow: Bool {
    switch self {
    case .app, .window: true
    case .element: false
    }
  }
}

public struct Step {
  public let title: String
  public let expected: String
  public let audit: StepAudit
  public let screenshot: StepScreenshot
  public let coverageExemptions: [CoverageExemption]
  let action: @MainActor (FlowContext) throws -> Void
  let assertions: @MainActor (FlowContext) throws -> Void
  let file: String
  let line: Int

  public init(
    _ title: String, expected: String, audit: StepAudit = .inherit, screenshot: StepScreenshot = .app, coverageExemptions: [CoverageExemption] = [],
    file: StaticString = #filePath, line: UInt = #line, action: @escaping @MainActor (FlowContext) throws -> Void,
    assertions: @escaping @MainActor (FlowContext) throws -> Void = { _ in }
  ) {
    self.title = title
    self.expected = expected
    self.audit = audit
    self.screenshot = screenshot
    self.coverageExemptions = coverageExemptions
    self.action = action
    self.assertions = assertions
    self.file = "\(file)"
    self.line = Int(line)
  }
}
