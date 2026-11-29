import Foundation
import Testing

@testable import ShadowUITesting

@Suite("FlowManifest", TestTimeLimit.quick)
struct FlowManifestTests {
  static let started = Date(timeIntervalSince1970: 1_795_689_300)

  static func sample() -> FlowManifest {
    FlowManifest(
      app: "Memoir", flowID: "memoir.onboarding.money-only", title: "Money-only onboarding", checklist: ["12.1"], tags: ["onboarding"], scenario: "fresh",
      device: UITestDevice(kind: .phone, model: "iPhone 17", os: "iOS 27.2"), testIdentifier: "OnboardingFlows/testShouldOnboardForMoneyOnly()",
      runID: "20261126-101500-f042187", startedAt: started, endedAt: started.addingTimeInterval(9), outcome: .failed,
      steps: [
        FlowManifest.Step(
          index: 1, title: "Choose Money", expected: "The steps are day, home currency, Home's limit, ready.", outcome: .failed,
          failure: FlowManifest.Failure(message: "boom", file: "OnboardingFlows.swift", line: 12), startedAt: started.addingTimeInterval(1),
          endedAt: started.addingTimeInterval(5), offsetStart: 1.2, offsetEnd: 4.8, screenshot: "memoir.onboarding.money-only/01-choose-money.png",
          audit: [FlowManifest.AuditIssue(kind: "contrast", description: "Low contrast", element: "memoir.x")], missingIdentifiers: ["Button “Done”"]),
        FlowManifest.Step(index: 2, title: "Ready", expected: "Today shows.", outcome: .skipped),
      ],
      rendezvous: [FlowManifest.RendezvousMark(marker: "phone:refund-written", at: started.addingTimeInterval(3))])
  }

  private static func object(_ manifest: FlowManifest) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: try manifest.jsonData()) as? [String: Any])
  }

  @Test("should encode exactly the keys of schema version 1")
  func shouldEncodeExactlyTheKeysOfSchemaVersionOne() throws {
    let object = try Self.object(Self.sample())
    #expect(
      Set(object.keys) == [
        "schemaVersion", "app", "flowID", "title", "checklist", "tags", "scenario", "device", "testIdentifier", "runID", "startedAt", "endedAt", "outcome", "steps",
        "rendezvous",
      ])
    #expect(object["schemaVersion"] as? Int == 1)
    #expect(object["outcome"] as? String == "failed")
    #expect(object["startedAt"] as? String == "2026-11-26T10:35:00Z")
    let device = try #require(object["device"] as? [String: Any])
    #expect(device as NSDictionary == ["kind": "phone", "model": "iPhone 17", "os": "iOS 27.2"] as NSDictionary)
    let steps = try #require(object["steps"] as? [[String: Any]])
    #expect(
      Set(steps[0].keys) == [
        "index", "title", "expected", "outcome", "failure", "startedAt", "endedAt", "offsetStart", "offsetEnd", "screenshot", "audit", "missingIdentifiers",
      ])
    #expect(steps[0]["failure"] as? NSDictionary == ["message": "boom", "file": "OnboardingFlows.swift", "line": 12] as NSDictionary)
    #expect(steps[0]["offsetStart"] as? Double == 1.2)
    #expect((steps[0]["audit"] as? [[String: Any]])?.first as? NSDictionary == ["kind": "contrast", "description": "Low contrast", "element": "memoir.x"] as NSDictionary)
    let rendezvous = try #require(object["rendezvous"] as? [[String: Any]])
    #expect(rendezvous.first as? NSDictionary == ["marker": "phone:refund-written", "at": "2026-11-26T10:35:03Z"] as NSDictionary)
  }

  @Test("should write null for an absent failure, screenshot, scenario, run id and instants")
  func shouldWriteNullForAbsentValues() throws {
    var manifest = Self.sample()
    manifest.scenario = nil
    manifest.runID = nil
    manifest.steps[1].failure = nil
    let text = String(decoding: try manifest.jsonData(), as: UTF8.self)
    let object = try Self.object(manifest)
    #expect(object["scenario"] is NSNull)
    #expect(object["runID"] is NSNull)
    let skipped = try #require((object["steps"] as? [[String: Any]])?[1])
    for key in ["failure", "startedAt", "endedAt", "offsetStart", "offsetEnd", "screenshot"] { #expect(skipped[key] is NSNull, "\(key)") }
    #expect(text.contains("\"screenshot\" : \"memoir.onboarding.money-only/01-choose-money.png\""))
  }

  @Test("should write keys in sorted order so two runs diff cleanly")
  func shouldWriteKeysInSortedOrder() throws {
    let text = String(decoding: try Self.sample().jsonData(), as: UTF8.self)
    let topLevel = text.split(separator: "\n").filter { $0.hasPrefix("  \"") }.map { $0.dropFirst(3).prefix { $0 != "\"" } }
    #expect(topLevel.map(String.init) == topLevel.map(String.init).sorted())
    #expect(try Self.sample().jsonData() == Self.sample().jsonData())
  }

  @Test("should read back what it wrote")
  func shouldReadBackWhatItWrote() throws {
    let manifest = Self.sample()
    #expect(try FlowManifest.decode(manifest.jsonData()) == manifest)
  }

  @Test("should write notes only when there are some, and read them back")
  func shouldWriteNotesOnlyWhenPresent() throws {
    var manifest = Self.sample()
    #expect(!String(decoding: try manifest.jsonData(), as: UTF8.self).contains("\"notes\""))
    manifest.notes = ["Relaunched once."]
    #expect(try FlowManifest.decode(manifest.jsonData()).notes == ["Relaunched once."])
  }

  @Test("should refuse text that is not a manifest")
  func shouldRefuseTextThatIsNotAManifest() {
    #expect(throws: FlowError.self) { try FlowManifest.decode(Data("{}".utf8)) }
  }
}
