import Foundation
import Synchronization
import Testing

@testable import ReaderCore

@Suite("GitHubPacer", TestTimeLimit.standard)
struct GitHubPacerTests {
  private static let pointsPerMinute = 900
  private static let catalog = URL(filePath: "/catalog")

  @Test func shouldStayBelowGitHubsPointsInEveryMinute() async throws {
    let uptime = ManualUptime()
    let pacer = uptime.pacer()
    var sent = [Duration]()
    for _ in 0..<3_000 {
      try await pacer.admit(token: "t", to: Self.catalog, isIndex: false)
      sent.append(uptime.now)
    }
    for (index, start) in sent.enumerated() where index % 50 == 0 {
      #expect(sent[index...].prefix { $0 < start + .seconds(60) }.count < Self.pointsPerMinute)
    }
    #expect(sent.prefix(GitHubPacer.burst).allSatisfy { $0 == .zero })
    #expect(uptime.now > .seconds(280) && uptime.now < .seconds(300))
  }

  @Test func shouldPaceEveryCatalogAndTokenTogether() async throws {
    let uptime = ManualUptime()
    let pacer = uptime.pacer()
    for _ in 0..<GitHubPacer.burst { try await pacer.admit(token: "a", to: Self.catalog, isIndex: false) }
    #expect(uptime.slept.isEmpty)
    try await pacer.admit(token: "b", to: Self.catalog, isIndex: false)
    #expect(uptime.slept == [GitHubPacer.interval])
  }

  @Test func shouldNeverHoldBackACatalogElsewhere() async throws {
    let pacer = GitHubPacer(now: { .zero }, sleep: { _ in try await Task.sleep(for: .seconds(3_600)) })
    for _ in 0..<GitHubPacer.burst { try await pacer.admit(token: "t", to: Self.catalog, isIndex: false) }
    await pacer.hold(token: "t", to: Self.catalog, after: .unavailable(status: 429, retryAfter: .seconds(60)))
    let server = CatalogServer()
    server.serve("index.json", try CatalogFixtures.index([]))
    var requester = try CatalogFixtures.client(server, credentials: FixedCredentials(token: "t")).requester
    requester.pacer = pacer
    for _ in 0..<5 { _ = try await CatalogClient(requester: requester, transport: server).fetchIndex(validator: nil) }
    #expect(server.requests.count == 5)
  }

  @Test func shouldStopWaitingWhenCancelledAndSendNothing() async throws {
    let waiting = Mutex(false)
    let pacer = GitHubPacer(
      now: { .zero },
      sleep: { _ in
        waiting.withLock { $0 = true }
        try await Task.sleep(for: .seconds(3_600))
      })
    for _ in 0..<GitHubPacer.burst { try await pacer.admit(token: "t", to: Self.catalog, isIndex: false) }
    let front = GitHubFront()
    var requester = try CatalogFixtures.client(front, url: GitHubFront.address, credentials: FixedCredentials(token: "t")).requester
    requester.pacer = pacer
    let client = CatalogClient(requester: requester, transport: front)
    let task = Task { await CatalogClientTests.error { try await client.fetchIndex(validator: nil) } }
    for _ in 0..<2_000 where !waiting.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
    #expect(waiting.withLock { $0 })
    task.cancel()
    #expect(await task.value?.code == "catalog.cancelled")
    #expect(front.requests.isEmpty)
  }

  @Test func shouldKeepTheLongerOfTwoHoldsAndCapItAtAnHour() async throws {
    let uptime = ManualUptime()
    let pacer = uptime.pacer()
    await pacer.hold(token: "t", to: Self.catalog, after: .unavailable(status: 403, retryAfter: .seconds(100_000)))
    await pacer.hold(token: "t", to: Self.catalog, after: .unavailable(status: 429, retryAfter: .seconds(60)))
    uptime.advance(by: .seconds(3_599))
    await #expect(throws: CatalogError.self) { try await pacer.admit(token: "t", to: Self.catalog, isIndex: false) }
    uptime.advance(by: .seconds(1))
    try await pacer.admit(token: "t", to: Self.catalog, isIndex: false)
  }
}
