import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowSync
import Testing

@testable import Folio

/// A page whose looks a newer version chose, changed here in its header and its options.
@MainActor
@Suite("The looks of a newer version’s page", TestTimeLimit.standard)
struct NewerPageTests {
  private static let icon: JSONValue = ["hologram": 1]
  private static let cover: JSONValue = ["film": ["seconds": 3]]
  private static let layout: JSONValue = ["font": "comic", "margin": 12]

  private static func open(_ fields: [String: JSONValue]) async throws -> (PageModel, Future, Task<Void, Never>) {
    let bench = try await LibraryBench()
    let future = Future(bench.workspace)
    try await future.write(fields, to: bench.notes.ref)
    let model = PageModel(page: bench.notes, services: LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults()), window: FolioWindowModel())
    let following = Task { await model.follow() }
    try await LibraryBench.until { page(model) != nil }
    return (model, future, following)
  }

  private static func page(_ model: PageModel) -> PageRecord? { model.contents.state.value??.header.page }

  @Test func shouldKeepItsLooksThroughOtherChanges() async throws {
    let (model, future, following) = try await Self.open(["icon": Self.icon, "cover": Self.cover, "layout": Self.layout])
    defer { following.cancel() }
    let (ref, page) = (model.page.ref, try #require(Self.page(model)))
    #expect(page.hasUnknownIcon && page.hasUnknownCover && page.layout.hasUnknownFont)
    model.setLayout { $0.isFullWidth = true }
    model.setFavorite(true)
    model.placeCover(at: 200)
    try await LibraryBench.until { Self.page(model)?.layout.isFullWidth == true && Self.page(model)?.favorite != nil }
    #expect(try await future.fields(["icon", "cover"], of: ref) == ["icon": Self.icon, "cover": Self.cover])
    #expect(try await future.member("font", in: "layout", of: ref) == "comic")
    model.setLayout { $0.font = .sans }
    try await LibraryBench.until { Self.page(model)?.layout.hasUnknownFont == false }
    #expect(try await future.member("margin", in: "layout", of: ref) == 12)
  }

  @Test func shouldReplaceItsLooksOnceOthersAreChosen() async throws {
    let (model, future, following) = try await Self.open(["icon": Self.icon, "cover": Self.cover])
    defer { following.cancel() }
    model.setIcon(nil)
    model.setCover(.color(.blue))
    try await LibraryBench.until { try await future.fields(["icon", "cover"], of: model.page.ref) == ["cover": PageCover.color(.blue).stored] }
  }

  @Test func shouldMoveAPictureWithoutTakingTheRestOfTheCover() async throws {
    let file = FileReference(blob: .random(), name: "a.png", type: "public.png", bytes: 1)
    let (model, future, following) = try await Self.open(["cover": ["file": file.stored, "offset": 500, "blur": 4]])
    defer { following.cancel() }
    model.placeCover(at: 200)
    try await LibraryBench.until { try await future.field("cover", of: model.page.ref) == ["file": file.stored, "offset": 200, "blur": 4] }
  }
}
