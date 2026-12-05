import Foundation
import XCTest

#if canImport(UIKit)
  import UIKit
#endif

enum XCUIElementTree {
  @MainActor
  static func node(of element: XCUIElement) throws -> UIElementNode { node(of: try element.snapshot()) }

  @MainActor
  static func node(of snapshot: any XCUIElementSnapshot) -> UIElementNode {
    UIElementNode(
      role: role(of: snapshot.elementType), identifier: snapshot.identifier, label: snapshot.label, title: snapshot.title, frame: snapshot.frame,
      children: snapshot.children.map(node(of:)))
  }

  static func role(of type: XCUIElement.ElementType) -> UIElementRole {
    switch type {
    case .application: .application
    case .window: .window
    case .keyboard: .keyboard
    case .alert: .alert
    case .button: .button
    case .textField: .textField
    case .secureTextField: .secureTextField
    case .textView: .textView
    case .searchField: .searchField
    case .switch: .switch
    case .toggle: .toggle
    case .checkBox: .checkBox
    case .picker: .picker
    case .popUpButton: .popUpButton
    case .stepper: .stepper
    case .datePicker: .datePicker
    case .menuButton: .menuButton
    case .link: .link
    case .tab: .tab
    case .segmentedControl: .segmentedControl
    case .slider: .slider
    case .radioGroup: .radioGroup
    case .radioButton: .radioButton
    case .comboBox: .comboBox
    case .scrollBar: .scrollBar
    default: .other
    }
  }
}

enum MacRunner {
  /// The Mac runner aborts in its first screenshot (CGS_REQUIRE_INIT) until the process has a window-server connection; Swift hides `NSApplicationLoad`, so it is looked up by name.
  static func connectToWindowServer() {
    #if os(macOS)
      guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "NSApplicationLoad") else { return }
      _ = unsafeBitCast(symbol, to: (@convention(c) () -> Bool).self)()
    #endif
  }
}

@MainActor
final class XCUIFlowDriver: FlowDriver {
  private let app: XCUIApplication
  private let device: UITestDevice
  private let testCase: XCTestCase
  private let recorder: FlowRecorder
  private let settler = ScreenshotSettler()
  private var activity: (any XCTActivity)?
  private static var windowWatch = LaunchWindowWatch()

  init(app: XCUIApplication, device: UITestDevice, testCase: XCTestCase, recorder: FlowRecorder) {
    MacRunner.connectToWindowServer()
    self.app = app
    self.device = device
    self.testCase = testCase
    self.recorder = recorder
  }

  func launch() -> Bool {
    app.launch()
    let relaunched = LaunchHealth.settle(in: app) {
      app.terminate()
      app.launch()
    }
    let appeared = LaunchHealth.windowAppears(in: app, within: Self.windowWatch.timeout)
    Self.windowWatch.record(windowAppeared: appeared)
    if !appeared {
      recorder.record(StepFailure(message: LaunchWindowWatch.missingWindowMessage, filePath: nil, line: nil))
      testCase.record(XCTIssue(type: .assertionFailure, compactDescription: LaunchWindowWatch.missingWindowMessage))
    }
    return relaunched
  }

  func runActivity(named name: String, _ body: () -> Void) {
    XCTContext.runActivity(named: name) { activity in
      self.activity = activity
      defer { self.activity = nil }
      body()
    }
  }

  func settledScreenshot(of target: StepScreenshot) -> Data? {
    settler.settle(capture: { capture(target) }, sleep: { Thread.sleep(forTimeInterval: $0) }, isBlank: { target.showsWindow && BlankFrame.isBlank(png: $0) })
      .map(UprightScreenshot.png)
  }

  func attachScreenshot(_ png: Data, named name: String) {
    let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
    attachment.name = name
    attachment.lifetime = .keepAlways
    if let activity { activity.add(attachment) } else { testCase.add(attachment) }
  }

  func attachManifest(_ data: Data) {
    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
    attachment.name = FlowManifest.attachmentName
    attachment.lifetime = .keepAlways
    testCase.add(attachment)
  }

  /// Every issue is collected and ignored here; the sequencer decides whether issues fail the step.
  func auditIssues() throws -> [FlowManifest.AuditIssue] {
    var issues: [FlowManifest.AuditIssue] = []
    try app.performAccessibilityAudit(for: .all) { issue in
      let element = issue.element.flatMap { $0.exists ? ($0.identifier.isEmpty ? $0.label : $0.identifier) : nil }
      issues.append(FlowManifest.AuditIssue(kind: AuditKind.name(rawValue: issue.auditType.rawValue), description: issue.compactDescription, element: element))
      return true
    }
    return issues
  }

  func elementTree() throws -> UIElementNode { try XCUIElementTree.node(of: app) }

  func report(_ failure: StepFailure) {
    let location = failure.filePath.map { XCTSourceCodeLocation(filePath: $0, lineNumber: failure.line ?? 0) }
    let context = location.map { XCTSourceCodeContext(location: $0) } ?? XCTSourceCodeContext()
    testCase.record(XCTIssue(type: .assertionFailure, compactDescription: failure.message, sourceCodeContext: context))
  }

  func isSkip(_ error: any Error) -> Bool { error is XCTSkip }

  /// A Mac screenshot of the whole screen would carry the owner's desktop into the report, so only the app's window or element is taken, and nothing when it is gone.
  private func capture(_ target: StepScreenshot) -> Data? {
    switch (target, device.kind) {
    case (.app, .phone), (.app, .pad): XCUIScreen.main.screenshot().pngRepresentation
    case (.app, .mac): shot(of: app.windows.firstMatch)
    case (.window(let identifier), _): shot(of: app.windows.matching(identifier: identifier).firstMatch)
    case (.element(let identifier), _): shot(of: app.descendants(matching: .any).matching(identifier: identifier).firstMatch)
    }
  }

  private func shot(of element: XCUIElement) -> Data? {
    guard element.exists else { return nil }
    return element.screenshot().pngRepresentation
  }
}

/// A screen shot in landscape keeps the display's portrait pixels and records the turn as orientation metadata, which the report's page ignores.
public enum UprightScreenshot {
  public static func png(_ data: Data) -> Data {
    #if canImport(UIKit)
      guard let image = UIImage(data: data), image.imageOrientation != .up else { return data }
      let format = UIGraphicsImageRendererFormat()
      format.scale = image.scale
      return UIGraphicsImageRenderer(size: image.size, format: format).pngData { _ in image.draw(at: .zero) }
    #else
      return data
    #endif
  }
}

/// Routes every issue XCTest records for the flow's test into the recorder, from whichever thread records it.
final class FlowIssueObserver: NSObject, XCTestObservation, Sendable {
  private let recorder: FlowRecorder
  private let testCase: ObjectIdentifier

  init(recorder: FlowRecorder, testCase: XCTestCase) {
    self.recorder = recorder
    self.testCase = ObjectIdentifier(testCase)
  }

  func testCase(_ testCase: XCTestCase, didRecord issue: XCTIssue) {
    guard ObjectIdentifier(testCase) == self.testCase else { return }
    let location = issue.sourceCodeContext.location
    recorder.record(StepFailure(message: issue.compactDescription, filePath: location?.fileURL.path(percentEncoded: false), line: location?.lineNumber))
  }
}
