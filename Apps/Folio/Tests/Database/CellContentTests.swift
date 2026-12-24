import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("What cells show", TestTimeLimit.quick)
struct CellContentTests {
  @Test("should show an empty check box as unchecked and any other empty value as nothing")
  func shouldShowEmptyValues() {
    #expect(CellContent(.empty, form: .type(.checkbox)) == .check(false))
    #expect(CellContent(.empty, form: .type(.number)) == .nothing)
    #expect(CellContent(.text(""), form: .title) == .nothing)
    #expect(CellContent(.options([]), form: .type(.select)) == .nothing)
    #expect(CellContent(.number(1), form: .unsupported("later")) == .unsupported)
  }

  @Test("should show the choices of several related rows as one set")
  func shouldJoinLists() {
    let (first, second) = (OptionID(UUID()), OptionID(UUID()))
    #expect(CellContent(.list([.options([first]), .empty, .options([second, first])]), form: .type(.rollup)) == .options([first, second]))
    #expect(CellContent(.list([.number(1), .number(1)]), form: .type(.rollup)) == .list([.number(1), .number(1)]))
    #expect(CellContent(.list([.options([first]), .number(1)]), form: .type(.formula)) == .list([.options([first]), .number(1)]))
    #expect(CellContent(.list([.empty]), form: .type(.rollup)) == .nothing)
  }

  @Test("should open only addresses that are safe to open")
  func shouldOpenSafeAddresses() {
    #expect(CellLink.web("https://example.com/a") != nil)
    #expect(CellLink.web("HTTP://example.com") != nil)
    for text in ["javascript:alert(1)", "file:///etc/passwd", "https://", "example.com", "", "folio://open"] { #expect(CellLink.web(text) == nil, "\(text)") }
    #expect(CellLink.email("ann@example.com")?.absoluteString == "mailto:ann@example.com")
    for text in ["ann", "ann@", "a b@example.com", "a@b@c"] { #expect(CellLink.email(text) == nil, "\(text)") }
    #expect(CellLink.phone("+49 (30) 123-45")?.absoluteString == "tel:+493012345")
    #expect(CellLink.phone("call me") == nil)
  }

  @Test("should leave out what every web address begins with")
  func shouldShortenAddresses() {
    #expect(CellLink.shortened("https://www.example.com/") == "example.com")
    #expect(CellLink.shortened("http://example.com/a/") == "example.com/a/")
    #expect(CellLink.shortened("https://") == "https://")
  }
}
