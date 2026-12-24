import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Palette", TestTimeLimit.quick)
@MainActor
struct PaletteTests {
  private static func page(_ title: String, marks: [Range<Int>]) -> PaletteItem {
    let id = PageID.new()
    return PaletteItem(id: "page/\(id.text)", target: .place(.page(id), focus: nil), icon: .page(nil, .page), title: title, marks: marks)
  }

  private static func workspace(_ titles: [String]) async throws -> (workspace: FolioWorkspace, pages: [PageID]) {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    var pages = [PageID]()
    for title in titles { pages.append(try await PageWrites(workspace).createPage(PageDraft(title: title)).page) }
    return (workspace, pages)
  }

  @Test func shouldMarkNeighboringLettersTogether() {
    #expect(PaletteMatcher.marks([0, 1, 3], in: "a🚀bc") == [0..<3, 4..<5])
    #expect(PaletteMatcher.marks([], in: "abc").isEmpty)
  }

  @Test func shouldFindAnActionByItsOtherWords() {
    let found = PaletteMatcher.actions("bin", among: PaletteAction.allCases)
    #expect(found.map(\.item.target).contains(.action(.trash)))
    #expect(found.first { $0.item.target == .action(.trash) }?.item.marks == [])
  }

  @Test func shouldPutPagesFirstUnlessAnActionHasTheWords() {
    let scattered = Self.page("Tall roof ash", marks: [0..<1, 5..<6])
    let whole = Self.page("Trash heap", marks: [0..<5])
    func kinds(_ title: PaletteItem, _ isWhole: Bool) -> [PaletteSection.Kind] {
      PaletteModel.sections(for: "trash", titles: [title], titleIsWhole: isWhole, texts: [], actions: [.trash], templates: []).map(\.kind)
    }
    #expect(kinds(scattered, false) == [.actions, .pages, .more])
    #expect(kinds(whole, true) == [.pages, .actions, .more])
  }

  @Test func shouldListRecentPagesAndActionsBeforeAnythingIsTyped() async throws {
    let (workspace, pages) = try await Self.workspace(["Plan", "Notes"])
    let model = PaletteModel(page: pages[0])
    #expect(model.itemToRun(inNewWindow: true) == nil && model.owedRun == true)
    await model.load(from: workspace)
    #expect(model.sections.map(\.kind) == [.recent, .actions])
    #expect(model.sections.first?.items.map(\.title) == ["Notes"], "the page on screen is left out")
    #expect(model.selected?.title == "Notes")
    #expect(!model.sections.flatMap(\.items).contains { $0.target == .action(.conflicts) })
  }

  @Test(arguments: [false, true]) func shouldOfferAWindowOnlyWhereThereCanBeOne(opensWindows: Bool) async throws {
    let (workspace, pages) = try await Self.workspace(["Plan"])
    let model = PaletteModel(page: pages[0], opensWindows: opensWindows)
    await model.load(from: workspace)
    let targets = model.sections.flatMap(\.items).map(\.target)
    #expect(targets.contains(.action(.openInNewWindow)) == opensWindows && targets.contains(.action(.history)))
  }

  @Test func shouldAnswerTheWordsThatAreThereNow() async throws {
    let (workspace, pages) = try await Self.workspace(["Plan", "Notes"])
    let model = PaletteModel(page: nil)
    await model.load(from: workspace)
    model.text = "plan"
    #expect(model.itemToRun(inNewWindow: false) == nil && model.owedRun == false)
    await model.match(in: workspace, pausing: false)
    #expect(model.answered == "plan")
    #expect(model.itemToRun(inNewWindow: false)?.target == .place(.page(pages[0]), focus: nil))
    let last = model.sections.last?.items.map(\.target)
    #expect(last == [.newPage("plan"), .search("plan")])
  }

  @Test func shouldKeepEveryRowApart() async throws {
    let (workspace, _) = try await Self.workspace(["Plan", "Plan"])
    let model = PaletteModel(page: nil)
    await model.load(from: workspace)
    model.text = "p"
    await model.match(in: workspace, pausing: false)
    let ids = model.sections.flatMap(\.items).map(\.id)
    #expect(Set(ids).count == ids.count)
  }
}
