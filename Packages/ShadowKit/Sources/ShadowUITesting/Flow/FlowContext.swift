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
  private let vaultKey: String
  private let recorder: FlowRecorder

  init(app: XCUIApplication, device: UITestDevice, environment: UITestEnvironment, launch: UITestLaunch, vaultKey: String, recorder: FlowRecorder) {
    self.app = app
    self.device = device
    self.environment = environment
    self.launch = launch
    self.vaultKey = vaultKey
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
    try tapWhenHittable(element, identifier: identifier, timeout: remaining(timeout, since: start), file: file, line: line)
  }

  public func toggle(_ identifier: String, timeout: TimeInterval = defaultTimeout, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) {
    let start = Date()
    let outer = try waitFor(identifier, timeout: timeout, file: file, line: line)
    guard outer.isEnabled || outer.wait(for: \.isEnabled, toEqual: true, timeout: remaining(timeout, since: start)) else {
      throw FlowStepError(.elementDisabled(identifier: identifier, timeout: timeout), file: file, line: line)
    }
    let nested = outer.switches.firstMatch
    try tapWhenHittable(nested.exists ? nested : outer, identifier: identifier, timeout: remaining(timeout, since: start), file: file, line: line)
  }

  @discardableResult
  public func reveal(
    _ identifier: String, maximumScrolls: Int = RevealPolicy.defaultMaximumScrolls, timeout: TimeInterval = defaultTimeout, file: StaticString = #filePath, line: UInt = #line
  ) throws(FlowStepError) -> XCUIElement {
    let start = Date()
    let target = element(identifier)
    var searchingTowardsEnd = true
    var hasReversed = false
    var lastDirection: RevealDirection?
    var signature = scrollSignature(of: target)
    for _ in 0..<maximumScrolls {
      let area = uncoveredArea()
      let frame: CGRect? = target.exists ? target.frame : nil
      if target.isHittable, let frame, RevealPolicy.isClear(frame, in: area) { return target }
      let direction = RevealPolicy.direction(of: frame, in: area, searchingTowardsEnd: searchingTowardsEnd)
      scrollDrag(direction, in: area)
      lastDirection = direction
      let after = scrollSignature(of: target)
      defer { signature = after }
      guard after == signature else { continue }
      guard frame == nil, !hasReversed else { break }
      hasReversed = true
      searchingTowardsEnd.toggle()
    }
    guard target.exists || target.waitForExistence(timeout: remaining(timeout, since: start)) else {
      throw FlowStepError(.elementNotRevealed(identifier: identifier, direction: lastDirection, existed: false), file: file, line: line)
    }
    guard target.isHittable || target.wait(for: \.isHittable, toEqual: true, timeout: remaining(timeout, since: start)) else {
      throw FlowStepError(.elementNotRevealed(identifier: identifier, direction: lastDirection, existed: true), file: file, line: line)
    }
    return target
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

  /// The run id stays the runner's and the vault key the flow's, so a relaunch with a changed launch (such as `sync = .cloudKitPaused` or a later clock) opens
  /// the same vault and zone.
  public func relaunch(with launch: UITestLaunch? = nil, file: StaticString = #filePath, line: UInt = #line) throws(FlowStepError) {
    let next = environment.launch(for: launch ?? self.launch)
    do {
      try next.relaunch(app, runID: environment.runID, vaultKey: vaultKey)
      let retried = try LaunchHealth.settle(in: app) { () throws(UITestLaunchError) in try next.relaunch(app, runID: environment.runID, vaultKey: vaultKey) }
      if retried { recorder.recordLaunchRetry() }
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

  private func remaining(_ timeout: TimeInterval, since start: Date) -> TimeInterval { max(1, timeout - Date().timeIntervalSince(start)) }

  private func scrollSignature(of target: XCUIElement) -> [String] {
    (target.exists ? ["\(target.frame)"] : []) + visibleIdentifiers()
  }

  private func uncoveredArea() -> CGRect {
    var area = app.windows.firstMatch.frame
    #if os(iOS)
      let bar = app.navigationBars.firstMatch
      if bar.exists, bar.frame.maxY > area.minY, bar.frame.maxY < area.maxY {
        area = CGRect(x: area.minX, y: bar.frame.maxY, width: area.width, height: area.maxY - bar.frame.maxY)
      }
      for covering in [app.keyboards.firstMatch, app.tabBars.firstMatch] where covering.exists && covering.frame.minY > area.minY && covering.frame.minY < area.maxY {
        area = CGRect(x: area.minX, y: area.minY, width: area.width, height: covering.frame.minY - area.minY)
      }
    #endif
    return area
  }

  private func scrollDrag(_ direction: RevealDirection, in area: CGRect) {
    #if os(macOS)
      app.windows.firstMatch.scroll(byDeltaX: 0, deltaY: direction == .towardsEnd ? -area.height / 3 : area.height / 3)
    #else
      let travel = area.height * RevealPolicy.travelFraction
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let x = area.minX + RevealPolicy.leadingInset
      let lower = origin.withOffset(CGVector(dx: x, dy: area.midY + travel / 2))
      let upper = origin.withOffset(CGVector(dx: x, dy: area.midY - travel / 2))
      let (from, to) = direction == .towardsEnd ? (lower, upper) : (upper, lower)
      from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.1)
    #endif
  }

  private func visibleIdentifiers() -> [String] {
    (try? XCUIElementTree.node(of: app))?.visibleIdentifiers() ?? []
  }
}
