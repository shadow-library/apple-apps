import FolioCore
import Foundation
import ShadowAppShell
import ShadowTestSupport
import Testing

@testable import Folio

@MainActor
@Suite("WorkspaceNameField", TestTimeLimit.standard)
struct WorkspaceNameFieldTests {
  private let unsaved = UnsavedWork()

  private func field(_ workspace: FolioWorkspace, pause: Duration = .seconds(3600)) -> WorkspaceNameField {
    WorkspaceNameField("", unsaved: unsaved, pause: pause) { text in
      try await WorkspaceSettings(workspace).update { $0.name = text }
    } fail: {
      Issue.record($0)
    }
  }

  private func stored(_ workspace: FolioWorkspace) async throws -> String { try await workspace.read { try $0.settings().name } }

  @Test("should store a name that was typed right before the app stops")
  func shouldSaveBeforeTheAppStops() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    let field = field(workspace)
    #expect(!unsaved.hasWork)
    field.text = "Ada’s "
    #expect(unsaved.hasWork)
    #expect(try await stored(workspace) == "")
    await unsaved.flushAll()
    #expect(try await stored(workspace) == "Ada’s")
    #expect(!unsaved.hasWork)

    field.hear("Ada’s")
    #expect(field.text == "Ada’s ", "the space before the next word stays")
    field.text = "Ada’s Notes"
    await field.save()
    #expect(try await stored(workspace) == "Ada’s Notes" && !unsaved.hasWork)
  }

  @Test("should store a name after a pause, also when the page has gone, and take one from another window only while nothing is typed")
  func shouldSaveAfterAPause() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    var gone: WorkspaceNameField? = field(workspace, pause: .milliseconds(20))
    gone?.text = "Notes"
    gone = nil
    try await LibraryBench.until { !unsaved.hasWork }
    #expect(try await stored(workspace) == "Notes")

    let other = field(workspace)
    other.hear("Notes")
    #expect(other.text == "Notes")
    other.text = "My Notes"
    other.hear("Work")
    #expect(other.text == "My Notes")
    await other.save()
    #expect(try await stored(workspace) == "My Notes")
  }
}
