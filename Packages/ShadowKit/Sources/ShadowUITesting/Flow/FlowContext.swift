import Foundation
import ShadowCore
import XCTest

@MainActor
public final class FlowContext {
  public static let defaultTimeout: TimeInterval = 30
  public static let sheetConfirmIdentifier = "shadow-sheet-confirm"
  /// An app marks its tab bar accessory with this id, since the accessory floats over the content and the tab bar's frame leaves it out.
  public static let bottomAccessoryIdentifier = "shadow-bottom-accessory"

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
    var stalls = 0
    for _ in 0..<maximumScrolls {
      let area = uncoveredArea(around: identifier)
      let frame = currentFrame(of: target)
      if let frame, canBeHit(target, in: area), RevealPolicy.isClear(frame, in: area) { return target }
      let direction = RevealPolicy.direction(of: frame, in: area, searchingTowardsEnd: searchingTowardsEnd)
      scrollDrag(direction, in: area, towards: identifier)
      lastDirection = direction
      let after = scrollSignature(of: target)
      defer { signature = after }
      guard after == signature else {
        stalls = 0
        continue
      }
      stalls += 1
      if stalls <= RevealPolicy.stallRetries {
        RunLoop.current.run(until: Date().addingTimeInterval(RevealPolicy.settleDelay))
        continue
      }
      guard frame == nil, !hasReversed else { break }
      hasReversed = true
      stalls = 0
      searchingTowardsEnd.toggle()
    }
    guard target.exists || target.waitForExistence(timeout: remaining(timeout, since: start)) else {
      throw FlowStepError(.elementNotRevealed(identifier: identifier, direction: lastDirection, existed: false), file: file, line: line)
    }
    guard waitUntilHittable(target, in: uncoveredArea(around: identifier), timeout: remaining(timeout, since: start)) else {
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
    element.tapOrClick()
  }

  /// A Mac segmented picker is a radio group that XCUITest never reports hittable, though its segments are. On iOS a text view may not be
  /// either, since its paragraphs are elements of their own, so its place has to do.
  private func canBeHit(_ element: XCUIElement, in area: CGRect) -> Bool {
    guard let snapshot = try? element.snapshot() else { return false }
    #if os(iOS)
      if snapshot.elementType == .textView, RevealPolicy.isClear(snapshot.frame, in: area) { return true }
    #endif
    return element.isHittable || (snapshot.elementType == .radioGroup && element.radioButtons.firstMatch.isHittable)
  }

  private func waitUntilHittable(_ element: XCUIElement, in area: CGRect, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !canBeHit(element, in: area) {
      guard Date() < deadline else { return false }
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    return true
  }

  private func remaining(_ timeout: TimeInterval, since start: Date) -> TimeInterval { max(1, timeout - Date().timeIntervalSince(start)) }

  private func scrollSignature(of target: XCUIElement) -> [String] {
    (currentFrame(of: target).map { ["\($0)"] } ?? []) + visibleIdentifiers()
  }

  /// Read from one snapshot, since an element that goes between `exists` and `frame` fails the test.
  private func currentFrame(of element: XCUIElement) -> CGRect? {
    (try? element.snapshot())?.frame
  }

  /// On the Mac, the part of the target's scroll view that its window shows below the toolbar, since a Settings window may be open beside the main one and a
  /// sheet's buttons cover what scrolls beneath them.
  private func uncoveredArea(around identifier: String) -> CGRect {
    #if os(macOS)
      let holding = app.windows.containing(.any, identifier: identifier).firstMatch
      let window = holding.exists ? holding : app.windows.firstMatch
      let bar = window.toolbars.firstMatch
    #else
      let window = app.windows.firstMatch
      let bar = app.navigationBars.firstMatch
    #endif
    var area = window.frame
    if bar.exists, bar.frame.maxY > area.minY, bar.frame.maxY < area.maxY {
      area = CGRect(x: area.minX, y: bar.frame.maxY, width: area.width, height: area.maxY - bar.frame.maxY)
    }
    #if os(iOS)
      for covering in [app.keyboards.firstMatch, app.tabBars.firstMatch, element(Self.bottomAccessoryIdentifier)]
      where covering.exists && covering.frame.minY > area.minY && covering.frame.minY < area.maxY {
        area = CGRect(x: area.minX, y: area.minY, width: area.width, height: covering.frame.minY - area.minY)
      }
      return area
    #else
      guard let holding = holdingScrollView(of: identifier, in: area) else { return area }
      return area.intersection(holding.frame)
    #endif
  }

  private func scrollDrag(_ direction: RevealDirection, in area: CGRect, towards identifier: String) {
    #if os(macOS)
      let center = scrollView(holding: identifier, in: area).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      center.scroll(byDeltaX: 0, deltaY: direction == .towardsEnd ? -area.height / 3 : area.height / 3)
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

  #if os(macOS)
    /// A scroll sent to the Mac window moves nothing, so it goes to the largest scroll view holding the target, or the largest on screen while the target is
    /// not in the tree yet. It is aimed at the view's centre, since XCUITest at times finds no hit point for a scroll view and fails the test.
    private func scrollView(holding identifier: String, in area: CGRect) -> XCUIElement {
      holdingScrollView(of: identifier, in: area) ?? largest(app.scrollViews, in: area) ?? app.windows.firstMatch
    }

    private func holdingScrollView(of identifier: String, in area: CGRect) -> XCUIElement? {
      largest(app.scrollViews.containing(.any, identifier: identifier), in: area)
    }

    private func largest(_ scrollViews: XCUIElementQuery, in area: CGRect) -> XCUIElement? {
      scrollViews.allElementsBoundByIndex.filter { $0.exists && !$0.frame.intersection(area).isEmpty }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
  #endif

  private func visibleIdentifiers() -> [String] {
    (try? XCUIElementTree.node(of: app))?.visibleIdentifiers() ?? []
  }
}
