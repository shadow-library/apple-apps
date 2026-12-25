import Testing

@testable import Folio

@Suite("What the links to a page show", TestTimeLimit.quick)
nonisolated struct BacklinksPartsTests {
  private static func parts(isLinked: Bool = true, _ title: String = "Trips", isBlank: Bool = true, isClosed: Bool = false) -> BacklinksParts {
    BacklinksParts(isLinked: isLinked, title: title, isBlank: isBlank, isClosed: isClosed)
  }

  @Test func shouldShowLinksAndThenMentions() {
    #expect(Self.parts() == [.heading, .links, .mentions])
    #expect(Self.parts(isBlank: false) == [.heading, .links, .mentions])
  }

  @Test func shouldTakeNoRoomWithoutLinks() {
    #expect(Self.parts(isLinked: false).isEmpty, "an empty folder or a database that nothing links to")
    #expect(Self.parts(isLinked: false, isClosed: true).isEmpty)
    #expect(Self.parts(isLinked: false, isBlank: false) == [.mentions], "a page with words can be named without a link")
  }

  @Test func shouldShowOnlyTheHeadingUntilItIsOpened() {
    #expect(Self.parts(isClosed: true) == [.heading])
    #expect(Self.parts(isBlank: false, isClosed: true) == [.heading])
  }

  @Test func shouldLookForNoShortName() {
    #expect(Self.parts("Go") == [.heading, .links] && Self.parts("") == [.heading, .links])
    #expect(Self.parts(isLinked: false, "Go", isBlank: false).isEmpty)
  }
}
