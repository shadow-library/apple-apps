import Foundation
import Testing

@testable import ReaderCore

@Suite("Novel wiki", TestTimeLimit.quick)
struct NovelWikiTests {
  private static let json = """
    {"format":1,"entries":[
      {"id":"mara","kind":"character","name":"The Keeper","names":[{"from":3,"is":"Mara"}],"about":[{"from":1,"is":"She keeps the lamp."}],
       "facts":[{"name":"Age","values":[{"from":1,"is":"22"},{"from":3,"is":"23"}]},{"name":"Debt","values":[{"from":2,"is":"Eleven minutes"},{"from":3}]}],
       "images":[{"sha256":"\(String(repeating: "a", count: 64))","from":2}],"later":true},
      {"id":"tide","kind":"weather","name":"The tide","about":[{"from":2,"is":"It takes."}]},
      {"id":"broken","kind":"item"}
    ]}
    """

  @Test("should show only what the chapters before the open one said, and that one's own once it is finished")
  func shouldFollowTheReader() throws {
    let wiki = try #require(NovelWiki(json: Self.json))
    func page(_ chapter: Int, isFinished: Bool = false) -> WikiPage? {
      wiki.pages(at: WikiPlace(chapter: chapter, isFinished: isFinished, first: 1)).first { $0.id == "mara" }
    }
    #expect(page(1)?.facts.map(\.text) == ["22"] && page(1)?.picture == nil)
    #expect(page(2, isFinished: true)?.facts.map(\.text) == ["22", "Eleven minutes"] && page(3)?.picture != nil)
    #expect(page(3)?.name == "The Keeper" && page(3)?.facts.first?.text == "22")
    #expect(page(4)?.name == "Mara" && page(4)?.facts.map(\.text) == ["23"] && page(4)?.facts.first?.earlier.map(\.text) == ["22"])
    #expect(wiki.pages(at: WikiPlace(chapter: 9, isFinished: false, first: 1)).map(\.kind) == [.known(.character), .unknown("weather")])
  }

  @Test("should read nothing from a newer format")
  func shouldRefuseANewerFormat() {
    #expect(NovelWiki(json: Self.json.replacingOccurrences(of: "\"format\":1", with: "\"format\":2")) == nil)
  }
}
