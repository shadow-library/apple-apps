import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

/// Any days of any devices end with every device showing the same, and with every word where its owner can find it. A failure names the seed that led to it and
/// what each device did. `FOLIO_DEVICE_SEEDS=1-200` tries those seeds instead of the few of every run.
@Suite("Devices agree", TestTimeLimit.property)
struct DeviceAgreementTests {
  /// How a series goes: what the storage does wrong, how the clocks are set, and how much happens.
  struct Weather: Sendable {
    var devices = 2
    var steps = 100
    var plan = FaultPlan.none
    var lag = 0.0
    var skews: [TimeInterval] = []
    var foldsSoon = false
    var hasStarter = false
    var isCareless = false
    /// The last device is away for this many days in the middle.
    var absence = 0.0
  }

  private static var seeds: [UInt64] {
    let bounds = ProcessInfo.processInfo.environment["FOLIO_DEVICE_SEEDS"]?.split(separator: "-").compactMap { UInt64($0) } ?? []
    guard let first = bounds.first, let last = bounds.last, first <= last else { return Array(1...4) }
    return Array(first...last)
  }

  @Test(arguments: seeds) func shouldAgreeAfterAnyDays(_ seed: UInt64) async throws { try await Self.live(Weather(), seed: seed) }

  @Test(arguments: seeds) func shouldAgreeOverAStorageThatFailsAndLags(_ seed: UInt64) async throws {
    try await Self.live(Weather(devices: 3, plan: .hostile, lag: 0.3, skews: [0, 100, -2400], foldsSoon: true), seed: seed &+ 1000)
  }

  @Test(arguments: seeds) func shouldAgreeWithADeviceThatComesBackAfterALongTime(_ seed: UInt64) async throws {
    try await Self.live(Weather(devices: 3, foldsSoon: true, hasStarter: true, absence: 75), seed: seed &+ 2000)
  }

  @Test(arguments: seeds) func shouldLoseNoWordsWhereOneDeviceDeletesWhatAnotherEdits(_ seed: UInt64) async throws {
    try await Self.live(Weather(isCareless: true), seed: seed &+ 3000)
  }

  static func live(_ weather: Weather, seed: UInt64) async throws {
    var random = SeededGenerator(seed: seed)
    let world = try DeviceWorld(weather.devices, seed: seed, plan: weather.plan, lag: weather.lag, skews: weather.skews, foldsSoon: weather.foldsSoon)
    var owners = world.devices.enumerated().map { DeviceOwner($0.element, first: UInt32($0.offset) * 0x5000, isCareless: weather.isCareless) }
    var log = [String]()
    for device in world.devices { device.setFaults(false) }
    if weather.hasStarter { for device in world.devices { _ = try await StarterContent.add(to: device.workspace) } }
    try await world.connect()
    await owners[0].settleIn(&random)
    try await world.settle()
    for device in world.devices { device.setFaults(true) }
    let away = weather.absence > 0 ? weather.steps / 3...weather.steps * 2 / 3 : nil
    for step in 0..<weather.steps {
      let isAway = away?.contains(step) ?? false
      let index = Int.random(in: 0..<(owners.count), using: &random)
      if isAway, index == owners.count - 1, Int.random(in: 0..<4, using: &random) > 0 { continue }
      world.time.advance(by: isAway ? weather.absence * 86_400 * 3 / Double(weather.steps) : Double.random(in: 0...(weather.foldsSoon ? 1200 : 20), using: &random))
      if Int.random(in: 0..<100, using: &random) == 0 { world.advance(days: Double.random(in: 0.5...2, using: &random)) }
      switch Int.random(in: 0..<10, using: &random) {
      case 0 where !(isAway && index == owners.count - 1):
        await owners[index].sync()
        await owners[index].refresh(&random)
      default: await owners[index].act(&random)
      }
      log += owners[index].takeLog().map { "\(step): \($0)" }
    }
    for index in owners.indices { await owners[index].finish() }
    var faults = owners.flatMap(\.faults)
    var finalText = KeptText()
    do {
      try await world.settle()
      faults += try await DeviceAgreement.faults(among: world.devices)
      let kept = try await finalText.load(from: world[0]).all
      let (written, copies) = (owners.reduce(into: Set()) { $0.formUnion($1.written) }, owners.reduce(into: Set()) { $0.formUnion($1.forgottenCopies) })
      let oneEach = Dictionary(grouping: copies, by: \.character).filter { $0.value.count > 1 }.keys
      let forgotten = owners.reduce(into: Set(oneEach)) { $0.formUnion($1.forgotten) }
      let lost = written.subtracting(forgotten).subtracting(kept).compactMap(\.unicodeScalars.first?.value).sorted()
      if !lost.isEmpty { faults.append("lost \(lost.count) of \(written.count) characters: \(lost.map { String($0, radix: 16) })") }
    } catch { faults.append("\(error)") }
    await world.end()
    if !faults.isEmpty { Issue.record("Seed \(seed) of \(weather):\n\(faults.joined(separator: "\n"))\n\(log.joined(separator: "\n"))") }
  }
}
