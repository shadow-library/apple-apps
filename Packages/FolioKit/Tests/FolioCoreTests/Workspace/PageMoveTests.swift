import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Moving pages", TestTimeLimit.property)
struct PageMoveTests {
  @Test func shouldMoveSeveralPagesInTheOrderGiven() async throws {
    let desk = try TestDesk()
    var ids = [PageID]()
    for title in ["a", "b", "c", "d"] { ids.append(try await desk.make(title)) }
    let before = try await desk.changeCount()
    try await desk.pages.move([ids[3], ids[0]], to: .workspace, at: .after(ids[1]))
    #expect(try await desk.outline() == ["b", "d", "a", "c"])
    #expect(try await desk.changeCount() == before + 2, "only what moved is written")
    try await desk.pages.move([ids[1], ids[2]], to: .page(ids[0]))
    #expect(try await desk.outline() == ["d", "a", " b", " c"])
    let count = try await desk.changeCount()
    #expect(try await desk.pages.move([ids[1], ids[2]], to: .page(ids[0]), at: .last).isEmpty)
    #expect(try await desk.changeCount() == count, "dropping pages where they are writes nothing")
  }

  @Test func shouldTakeAPageAlongInsideItsAncestor() async throws {
    let desk = try TestDesk()
    let (target, a) = (try await desk.make("target"), try await desk.make("a"))
    let inner = try await desk.make("inner", in: .page(a))
    #expect(try await desk.pages.move([inner, a, a, .new()], to: .page(target)) == [a])
    #expect(try await desk.outline() == ["target", " a", "  inner"])
  }

  @Test func shouldRefuseToPutAPageIntoItself() async throws {
    let desk = try TestDesk()
    let a = try await desk.make("a")
    let b = try await desk.make("b", in: .page(a))
    let c = try await desk.make("c", in: .page(b))
    #expect(await desk.refusal { try await desk.pages.move([a], to: .page(a)) } == .moveIntoItself)
    #expect(await desk.refusal { try await desk.pages.move([a], to: .page(c)) } == .moveIntoItself)
    #expect(await desk.refusal { try await desk.pages.move([.new()], to: .page(c)) } == .absent)
    let tree = try await desk.sidebar()
    #expect(!tree.accepts([a], into: c) && tree.accepts([c], into: a) && tree.accepts([a], into: nil))
    #expect(try await desk.outline() == ["a", " b", "  c"])
  }

  @Test func shouldOfferALockedPageOnlyThePlacesAmongItsSiblings() async throws {
    let desk = try TestDesk()
    let home = try await desk.make("home")
    let other = try await desk.make("other")
    let locked = try await desk.make("locked", in: .page(home))
    try await desk.pages.setLocked(true, locked)
    let tree = try await desk.sidebar()
    #expect(tree.accepts([locked], into: home) && !tree.accepts([locked], into: other) && !tree.accepts([locked], into: nil))
    #expect(await desk.refusal { try await desk.pages.move([locked], to: .page(other)) } == .pageLocked)
  }

  @Test func shouldTurnAPageIntoARowAndBackWithItsValues() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "Database", starter: DatabaseDraft.Starter())).page
    let property = try #require(try await desk.workspace.read { try $0.properties(of: database).last }).id
    let value = CellValue.date(DateValue(CivilDate(dayNumber: 20_000)))
    let row = try await desk.pages.createRow(in: database, titled: "Row", cells: [property: value])
    try await desk.pages.move([row], to: .workspace, at: .first)
    #expect(try await desk.outline() == ["Row", "Database"])
    #expect(try await desk.header(row)?.database == nil)
    try await desk.pages.move([row], to: .page(database))
    #expect(try await desk.header(row)?.database?.title == "Database")
    #expect(try await desk.workspace.read { try $0.cells(ofRowsIn: database) } == [row: [property: value]])
    let folder = try await desk.pages.createFolder(titled: "Folder")
    #expect(await desk.refusal { try await desk.pages.move([folder], to: .database(database)) } == .folderPlace)
    #expect(await desk.refusal { try await desk.pages.move([database], to: .database(database)) } == .moveIntoItself)
  }

  @Test func shouldTakeThePlaceInTheBodyAlong() async throws {
    let desk = try TestDesk()
    let old = try await desk.addPage("old", [BlockBranch(Block(.paragraph, "text"))])
    let new = try await desk.addPage("new", [BlockBranch(Block(.paragraph, "text"))])
    let made = try await desk.pages.createPage(PageDraft(title: "child"), in: .page(old), linkedAt: BlockPosition(index: 0))
    let plain = try await desk.make("unlinked", in: .page(old))
    try await desk.pages.move([made.page, plain], to: .page(new))
    #expect(try await desk.links(on: old).isEmpty)
    #expect(try await desk.links(on: new) == [made.page], "a page no block showed gets none")
    #expect(try await desk.blocks(of: new).roots.last == made.link)
    #expect(try await desk.header(new)?.children.map(\.isInBody) == [true, false])
    try await desk.pages.move([made.page], to: .workspace)
    #expect(try await desk.links(on: new).isEmpty)
    try await desk.pages.move([made.page, plain], to: .page(old), linkedAt: BlockPosition(index: 1))
    let body = try await desk.blocks(of: old)
    #expect(body.roots.map { body[$0]?.type.known } == [.paragraph, .pageLink, .pageLink])
    #expect(try await desk.links(on: old) == [made.page, plain])
    try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store)
  }

  @Test func shouldNeverShowAPageTwiceInOneBody() async throws {
    let desk = try TestDesk()
    let old = try await desk.make("old")
    let new = try await desk.make("new")
    let child = try await desk.pages.createPage(PageDraft(title: "child"), in: .page(old), linkedAt: BlockPosition(index: 0)).page
    try await desk.edit(new) { tree in
      tree.insert([BlockBranch(PageLinks.block(showing: child, variant: .known(.page), id: .new())), BlockBranch(Block(.paragraph, "end"))], at: BlockPosition(index: 0))
    }
    try await desk.pages.move([child], to: .page(new))
    #expect(try await desk.links(on: new) == [child])
    #expect(try await desk.links(on: old).isEmpty)
    try await desk.pages.move([child], to: .page(new), linkedAt: BlockPosition(index: 2))
    let body = try await desk.blocks(of: new)
    #expect(body.roots.map { body[$0]?.type.known } == [.paragraph, .pageLink])
  }

  @Test func shouldLeaveALockedBodyAlone() async throws {
    let desk = try TestDesk()
    let old = try await desk.make("old")
    let child = try await desk.pages.createPage(PageDraft(title: "child"), in: .page(old), linkedAt: BlockPosition(index: 0)).page
    try await desk.pages.setLocked(true, old)
    try await desk.pages.move([child], to: .workspace)
    #expect(try await desk.links(on: old) == [child])
    #expect(try await desk.outline() == ["old", "child"])
  }

  @Test func shouldKeepOnePlaceWhenTwoDevicesMoveOnePage() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let (a, b, c) = (try await desk.make("a"), try await desk.make("b"), try await desk.make("c"))
    let child = try await desk.pages.createPage(PageDraft(title: "child"), in: .page(a), linkedAt: BlockPosition(index: 0)).page
    try await desk.send(to: other)
    try await desk.pages.move([child], to: .page(b))
    other.advance(by: 5)
    try await other.pages.move([child], to: .page(c))
    try await desk.exchange(with: other)
    for device in [desk, other] {
      #expect(try await device.outline() == ["a", "b", "c", " child"])
      #expect(try await device.links(on: a).isEmpty)
      #expect(try await device.links(on: b).isEmpty)
      #expect(try await device.links(on: c) == [child])
    }
  }

  @Test func shouldShowALoopTheSameWayEverywhereUntilItIsUndone() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let (a, b) = (try await desk.make("a"), try await desk.make("b"))
    let inner = try await desk.make("inner", in: .page(b))
    try await desk.send(to: other)
    try await desk.pages.move([a], to: .page(inner))
    try await other.pages.move([b], to: .page(a))
    try await desk.exchange(with: other)
    let outline = try await desk.outline()
    #expect(outline.count == 3, "nothing is lost")
    #expect(try await other.outline() == outline)
    let top = try #require(try await desk.sidebar().roots.first)
    #expect(top.id == [a, b, inner].min())
    for page in [a, b, inner] {
      let path = try #require(try await desk.header(page)).path.map(\.id)
      #expect(try await path == desk.sidebar().ancestors(of: page))
      #expect(try await desk.workspace.read { try $0.isLive(page) })
    }
    try await desk.pages.move([top.id], to: .workspace)
    try await desk.exchange(with: other)
    #expect(try await desk.outline() == outline)
    #expect(try await desk.workspace.read { try $0.ancestors(of: top.id) }.isEmpty)
  }

  @Test func shouldEndAlikeAfterRandomMovesOnTwoDevices() async throws {
    try await forAll(iterations: 4) { generator in
      let desks = [try TestDesk(seed: 1), try TestDesk(seed: 2)]
      var ids = [PageID]()
      for index in 0..<8 {
        let parent = index > 3 ? PageContainer.page(ids[index - 4]) : .workspace
        ids.append(try await desks[0].pages.createPage(PageDraft(title: "\(index)"), in: parent, linkedAt: index > 3 ? BlockPosition(index: 0) : nil).page)
      }
      try await desks[0].send(to: desks[1])
      for _ in 0..<5 {
        for desk in desks {
          desk.advance(by: Double(generator.next() % 5))
          for _ in 0..<3 {
            let page = ids[Int(generator.next() % 8)]
            let target = ids[Int(generator.next() % 8)]
            let isTop = generator.next() % 4 == 0
            let refusal = await desk.refusal { try await desk.pages.move([page], to: isTop ? .workspace : .page(target), at: generator.next() % 2 == 0 ? .first : .last) }
            #expect(refusal == nil || refusal == .moveIntoItself)
          }
        }
        try await desks[0].exchange(with: desks[1])
        let outline = try await desks[0].outline()
        #expect(outline.count == 8)
        #expect(try await desks[1].outline() == outline)
      }
      var shown = [PageID: Int]()
      for id in ids { for link in try await desks[0].links(on: id) { shown[link, default: 0] += 1 } }
      #expect(shown.values.allSatisfy { $0 == 1 }, "a page is shown in one body at most")
      for desk in desks { try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store) }
    }
  }

  @Test func shouldPutMovedPagesBackWithTheirBlocks() async throws {
    let desk = try TestDesk()
    let parent = try await desk.make("parent")
    let other = try await desk.make("other")
    var ids = [PageID]()
    for (index, title) in ["a", "b", "c", "d"].enumerated() {
      ids.append(try await desk.pages.createPage(PageDraft(title: title), in: .page(parent), linkedAt: title == "d" ? nil : BlockPosition(index: index)).page)
    }
    // The body shows them in another order than the list of subpages.
    try await desk.edit(parent) { tree in
      let shown = tree.roots
      tree.move([shown[2]], to: BlockPosition(index: 0))
    }
    let (outline, links) = (try await desk.outline(), try await desk.links(on: parent))
    #expect(links == [ids[2], ids[0], ids[1]])
    for target in [PageContainer.page(other), .workspace] {
      let chosen = [ids[3], ids[2], ids[0]]
      let origins = try await desk.pages.origins(of: chosen)
      try await desk.pages.move(chosen, to: target, at: .first)
      #expect(try await desk.outline() != outline)
      try await desk.pages.putBack(origins)
      #expect(try await desk.outline() == outline)
      #expect(try await desk.links(on: parent) == links)
      #expect(try await desk.links(on: other).isEmpty)
    }
    let reordered = try await desk.pages.origins(of: [ids[1]])
    try await desk.pages.move([ids[1]], to: .page(parent), at: .first)
    try await desk.pages.putBack(reordered)
    #expect(try await desk.outline() == outline)
    #expect(try await desk.links(on: parent) == links)
  }

  @Test func shouldPutPagesBackIntoAParentLockedSinceAndPassOverThoseGone() async throws {
    let desk = try TestDesk()
    let parent = try await desk.make("parent")
    let kept = try await desk.pages.createPage(PageDraft(title: "kept"), in: .page(parent), linkedAt: BlockPosition(index: 0)).page
    let gone = try await desk.make("gone", in: .page(parent))
    let origins = try await desk.pages.origins(of: [kept, gone])
    try await desk.pages.move([kept, gone], to: .workspace)
    try await desk.pages.setLocked(true, parent)
    try await desk.pages.trash([gone])
    try await desk.pages.deleteForever([gone])
    try await desk.pages.putBack(origins)
    #expect(try await desk.outline() == ["parent", " kept"])
    #expect(try await desk.links(on: parent).isEmpty)
  }
}
