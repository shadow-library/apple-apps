import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Page places", TestTimeLimit.quick)
nonisolated struct PagePlacesTests {
  @Test func shouldKeepTheLastPlaceOfAPage() {
    var places = PagePlaces()
    let (page, first, second) = (PageID.new(), BlockID.new(), BlockID.new())
    #expect(places.block(on: page) == nil)
    places.leave(page, at: first)
    places.leave(page, at: second)
    #expect(places.block(on: page) == second && places.entries.count == 1)
    places.leave(page, at: nil)
    #expect(places.block(on: page) == nil && places.entries.isEmpty)
  }

  @Test func shouldForgetThePagesLeftLongestAgo() {
    var places = PagePlaces()
    let pages = (0..<PagePlaces.kept + 5).map { _ in PageID.new() }
    for page in pages { places.leave(page, at: .new()) }
    #expect(places.entries.count == PagePlaces.kept)
    #expect(pages.prefix(5).allSatisfy { places.block(on: $0) == nil } && pages.dropFirst(5).allSatisfy { places.block(on: $0) != nil })
  }

  @Test func shouldComeBackFromTheDefaults() throws {
    let suite = "test.shadow.apps.folio.places.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var places = PagePlaces(in: defaults)
    #expect(places == PagePlaces())
    let (page, block) = (PageID.new(), BlockID.new())
    places.leave(page, at: block)
    places.save(in: defaults)
    #expect(PagePlaces(in: defaults).block(on: page) == block)
  }
}
