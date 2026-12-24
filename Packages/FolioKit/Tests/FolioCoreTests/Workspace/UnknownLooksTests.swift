import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

/// Icons and covers of a newer version of the app.
@Suite("UnknownLooks", TestTimeLimit.quick)
struct UnknownLooksTests {
  private static let icon: JSONValue = .object(["drawing": .string("a cat"), "speed": .int(2)])

  @Test(arguments: [
    (PageField.icon, icon), (.cover, icon), (.cover, .object(["color": .string("teal-2040")])), (.cover, .string("sunset")),
  ])
  func shouldShowAPageWithoutTheLookItDoesNotKnowAndKeepThat(_ field: PageField, _ stored: JSONValue) async throws {
    let desk = try TestDesk()
    let page = try await desk.make("Page")
    try await desk.workspace.write { _, transaction in _ = try transaction.set(page.ref, [field.rawValue: stored]) }
    #expect(try await desk.outline() == ["Page"])
    let record = try #require(try await desk.page(page))
    #expect(field == .icon ? record.icon == nil && record.hasUnknownIcon : record.cover == nil && record.hasUnknownCover)

    try await desk.pages.rename(page, to: "Renamed")
    let copy = try await desk.pages.duplicate(page, suffix: " copy")
    for id in [page, copy] {
      let kept = try #require(try await desk.workspace.store.read { try $0.state(of: id.ref) })
      guard case .record(let fields) = kept else {
        Issue.record("the page is not a record: \(kept)")
        continue
      }
      #expect(fields[field: field.rawValue]?.value == stored)
    }
  }

  @Test func shouldReadTheSettingsOfAWorkspaceWithAnIconItDoesNotKnow() async throws {
    let desk = try TestDesk()
    let page = try await desk.make("Page")
    try await desk.workspace.write { _, transaction in
      try SettingsRecord(name: "Notes", trashDays: 0).create(in: &transaction)
      _ = try transaction.set(FolioKey.settings.ref, [SettingsField.icon.rawValue: Self.icon])
    }
    let settings = try await desk.workspace.read { try $0.settings() }
    #expect(settings.name == "Notes" && settings.trashDays == 0 && settings.icon == nil && settings.hasUnknownIcon)
    try await desk.pages.trash([page])
    desk.advance(by: 90 * 86_400)
    #expect(try await desk.pages.expireTrash(by: .trusted).pages == 0)
  }
}
