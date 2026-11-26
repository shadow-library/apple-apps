import Foundation
import ShadowCore
import XCTest

@MainActor
public final class FlowContext {
  public static let defaultTimeout: TimeInterval = 30
  public static let sheetConfirmIdentifier = "shadow-sheet-confirm"

  public let app: XCUIApplication
  public let device: UITestDevice
  public let environment: UITestEnvironment
  public private(set) var launch: UITestLaunch
  private let recorder: FlowRecorder

  init(app: XCUIApplication, device: UITestDevice, environment: UITestEnvironment, launch: UITestLaunch, recorder: FlowRecorder) {
    self.app = app
    self.device = device
    self.environment = environment
    self.launch = launch
    self.recorder = recorder
  }

  public func element(_ identifier: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: identifier).firstMatch
  }

  @discardableResult
  public func waitFor(_ identifier: String, timeout: TimeInterval = defaultTimeout, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) -> XCUIElement {
    let element = element(identifier)
    guard element.waitForExistence(timeout: timeout) else {
      throw FlowStepError(.elementMissing(identifier: identifier, timeout: timeout, onScreen: visibleIdentifiers()), file: file, line: line)
    }
    return element
  }

  public func waitForAbsence(_ identifier: String, timeout: TimeInterval = defaultTimeout, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) {
    guard element(identifier).waitForNonExistence(timeout: timeout) else {
      throw FlowStepError(.elementStillPresent(identifier: identifier, timeout: timeout), file: file, line: line)
    }
  }

  public func tap(_ identifier: String, timeout: TimeInterval = defaultTimeout, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) {
    let start = Date()
    let element = try waitFor(identifier, timeout: timeout, file: file, line: line)
    try tapWhenHittable(element, identifier: identifier, timeout: max(1, timeout - Date().timeIntervalSince(start)), file: file, line: line)
  }

  public func type(_ text: String, into identifier: String, timeout: TimeInterval = defaultTimeout, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) {
    try tap(identifier, timeout: timeout, file: file, line: line)
    element(identifier).typeText(text)
  }

  /// A sheet's confirm button sits in its navigation bar on most iPhones but not on every device, so it is found by identifier, inside `sheet` when given.
  public func confirmSheet(
    _ confirm: String = sheetConfirmIdentifier, in sheet: String? = nil, timeout: TimeInterval = defaultTimeout, file: StaticString = #filePath, line: UInt = #line
  ) throws(FlowStepError) {
    guard let sheet else { return try tap(confirm, timeout: timeout, file: file, line: line) }
    let container = try waitFor(sheet, timeout: timeout, file: file, line: line)
    let button = container.descendants(matching: .any).matching(identifier: confirm).firstMatch
    guard button.waitForExistence(timeout: timeout) else {
      throw FlowStepError(.elementMissing(identifier: confirm, timeout: timeout, onScreen: visibleIdentifiers()), file: file, line: line)
    }
    try tapWhenHittable(button, identifier: confirm, timeout: timeout, file: file, line: line)
  }

  /// The run id stays the runner's, so a relaunch with a changed launch (such as `sync = .cloudKitPaused`) opens the same vault and zone.
  public func relaunch(with launch: UITestLaunch? = nil, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) {
    let next = launch ?? self.launch
    do {
      try next.relaunch(app, runID: environment.runID)
    } catch {
      throw FlowStepError(.launchOptions(error), file: file, line: line)
    }
    self.launch = next
  }

  public func sendToBackground() { UITestLaunch.sendToBackground(app) }

  public func bringToForeground() { UITestLaunch.bringToForeground(app) }

  public func signal(_ marker: String, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) {
    do {
      recorder.record(try rendezvous().signal(marker))
    } catch {
      throw FlowStepError(error, file: file, line: line)
    }
  }

  public func waitForMarker(
    _ marker: String, from other: UITestDevice.Kind, timeout: TimeInterval = Rendezvous.defaultTimeout, file: StaticString = #filePath, line: UInt = #line
  ) throws(FlowStepError) {
    do {
      recorder.record(try rendezvous().wait(for: marker, from: other, timeout: timeout))
    } catch {
      throw FlowStepError(error, file: file, line: line)
    }
  }

  private func rendezvous() throws(FlowError) -> Rendezvous {
    guard let directory = environment.rendezvousDirectory else { throw .rendezvousUnavailable }
    return Rendezvous(directory: directory, device: device.kind)
  }

  private func tapWhenHittable(_ element: XCUIElement, identifier: String, timeout: TimeInterval, file: StaticString, line: UInt) throws(FlowStepError) {
    guard element.isHittable || element.wait(for: \.isHittable, toEqual: true, timeout: timeout) else {
      throw FlowStepError(.elementNotHittable(identifier: identifier, timeout: timeout), file: file, line: line)
    }
    element.tap()
  }

  private func visibleIdentifiers() -> [String] {
    (try? XCUIElementTree.node(of: app))?.visibleIdentifiers() ?? []
  }
}
