import Foundation
import Testing

@testable import MemoirCore

@Suite("Memoir replay scenario vectors", TestTimeLimit.quick)
struct ReplayScenarioVectorTests {
  @Test func shouldCoverEveryScenarioGroup() throws {
    let sources = Set(try ReplayScenario.all().map(\.source))
    let specs: Set<String> = ["day-stamp", "compassion-commands", "lock-capacity", "reschedule-window", "quick-log-day", "rollover"]
    #expect(specs.isSubset(of: sources))
  }

  @Test(arguments: try ReplayScenario.all().map(\.id))
  func shouldMatchTheReferenceStepByStep(_ id: String) throws {
    let scenario = try #require(try ReplayScenario.all().first { $0.id == id })
    let run = try ReplayScenarioRun(scenario)
    #expect(run.state.halt == nil)
    for (index, (native, reference)) in zip(run.outcomes, scenario.expected.steps).enumerated() {
      #expect(native == reference, "step \(index) \(scenario.steps[index].type): native \(native), reference \(reference)")
    }
  }

  @Test(arguments: try ReplayScenario.all().map(\.id))
  func shouldEndInTheReferenceState(_ id: String) throws {
    let scenario = try #require(try ReplayScenario.all().first { $0.id == id })
    let native = try ReplayScenarioRun(scenario).snapshot.sorted
    let reference = scenario.expected.state.sorted
    #expect(native.hero == reference.hero)
    #expect(native.events == reference.events)
    #expect(native.logs == reference.logs)
    #expect(native.reschedules == reference.reschedules)
    #expect(native.streaks == reference.streaks)
    #expect(native.shieldConsumptions == reference.shieldConsumptions)
    #expect(native.counters == reference.counters)
    #expect(native.achievements == reference.achievements)
    #expect(native.titles == reference.titles)
    #expect(native.cosmetics == reference.cosmetics)
    #expect(native.displayedTitle == reference.displayedTitle)
    #expect(native.pendingReturnerShields == reference.pendingReturnerShields)
    #expect(native.days == reference.days)
    #expect(native.comebackEvents == reference.comebackEvents)
    #expect(native.recoveries == reference.recoveries)
    #expect(native.metrics == reference.metrics)
    #expect(native.quickLogs == reference.quickLogs)
  }
}
