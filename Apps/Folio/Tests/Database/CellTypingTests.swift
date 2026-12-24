import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Typing into cells", TestTimeLimit.quick)
struct CellTypingTests {
  private let english = Locale(identifier: "en_US")
  private let german = Locale(identifier: "de_DE")

  @Test("should start a number without separators, in the owner's way of writing decimals")
  func shouldWriteNumbersPlainly() {
    #expect(CellTyping.text(of: .number(Decimal(12345) / 10), as: .number(.grouped), locale: english) == "1234.5")
    #expect(CellTyping.text(of: .number(Decimal(12345) / 10), as: .number(.currency), locale: german) == "1234,5")
    #expect(CellTyping.text(of: .number(Decimal(125) / 1000), as: .number(.percent), locale: english) == "12.5%")
    #expect(CellTyping.text(of: .empty, as: .words, locale: english) == "")
  }

  @Test("should read what it wrote back as the same number", arguments: [NumberStyle.plain, .grouped, .percent, .currency])
  func shouldReadNumbersBack(style: NumberStyle) {
    let number = Decimal(-7625) / 100
    for locale in [english, german] {
      #expect(CellTyping.number(CellTyping.text(of: .number(number), as: .number(style), locale: locale), style: style, locale: locale) == number)
    }
  }

  @Test("should take a bare number in a property of percentages as a percentage")
  func shouldReadBarePercentages() {
    #expect(CellTyping.number("25", style: .percent, locale: english) == Decimal(25) / 100)
    #expect(CellTyping.number("25%", style: .percent, locale: english) == Decimal(25) / 100)
    #expect(CellTyping.number("25", style: .plain, locale: english) == 25)
  }

  @Test("should refuse words in a number and let a cell be cleared")
  func shouldRefuseWordsInNumbers() {
    #expect(!CellTyping.fits("soon", as: .number(.plain), locale: english))
    #expect(CellTyping.fits(" ", as: .number(.plain), locale: english))
    #expect(CellTyping.fits("soon", as: .words, locale: english))
  }

  @Test("should refuse what is no address, email address or phone number")
  func shouldRefuseWhatIsNoAddress() {
    let kinds: [(CellEditorKind.TextInput, fits: [String], not: [String])] = [
      (.url, ["example.com", "mailto:ann@example.com", ""], ["my site", "example"]), (.email, ["ann@example.com", " "], ["ann", "ann @example.com"]),
      (.phone, ["+1 555 0100", "tel:555"], ["later"]),
    ]
    for (input, fitting, refused) in kinds {
      for text in fitting { #expect(CellTyping.fits(text, as: input, locale: english), "\(text)") }
      for text in refused { #expect(!CellTyping.fits(text, as: input, locale: english), "\(text)") }
    }
  }

  @Test("should keep the styles of the words that stayed")
  func shouldKeepStyles() {
    let old = RichText("Call ") + RichText("Ann", InlineStyle(marks: .bold)) + RichText(" today")
    let edited = CellTyping.edited(old, to: "Call Anna tomorrow")
    #expect(edited.plain == "Call Anna tomorrow")
    #expect(edited.style(at: 6).marks == .bold)
    #expect(edited.style(at: 0).marks.isEmpty)
    #expect(edited.style(at: 12).marks.isEmpty)
    #expect(CellTyping.edited(old, to: old.plain) == old)
    #expect(CellTyping.edited(old, to: "").plain.isEmpty)
  }

  @Test("should edit each type in its own way and what is worked out in none")
  func shouldChooseTheEditor() {
    let id = PropertyID(UUID())
    #expect(CellEditorKind(.title, .title) == .text(.title))
    #expect(CellEditorKind(.tags, .tags) == .tags)
    #expect(CellEditorKind(.property(id), .type(.multiSelect)) == .options(id, many: true))
    #expect(CellEditorKind(.property(id), .type(.status)) == .options(id, many: false))
    #expect(CellEditorKind(.property(id), .type(.number), numberStyle: .percent) == .text(.number(.percent)))
    for type in [PropertyType.formula, .rollup, .createdTime, .editedTime] { #expect(CellEditorKind(.property(id), .type(type)) == .none) }
    #expect(CellEditorKind(.created, .type(.createdTime)) == .none)
    #expect(CellEditorKind(.property(id), .unsupported("later")) == .none)
  }
}
