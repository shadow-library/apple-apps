import Foundation
import Testing
import UniformTypeIdentifiers

@testable import Folio

@Suite("What another app hands over", TestTimeLimit.quick)
struct ProvidedContentTests {
  @Test func shouldTakeATextFileAsAFile() {
    for type in [UTType.plainText, .commaSeparatedText, .json, .rtf, .swiftSource] { #expect(ProvidedFile.part(among: [type]) == .content(type), "\(type)") }
  }

  @Test func shouldTakeWordsAsWords() {
    #expect(ProvidedFile.part(among: [.utf8PlainText]) == nil)
    #expect(ProvidedFile.part(among: [.rtf, .utf8PlainText]) == nil)
    #expect(ProvidedFile.part(among: [.html, .rtf]) == nil)
    #expect(ProvidedFile.part(among: [.url, .plainText]) == nil)
    #expect(ProvidedFile.part(among: [.png, BlockDropTypes.blocks]) == nil)
  }

  @Test func shouldFollowTheAddressOfAFileInsteadOfKeepingItAsOne() {
    #expect(ProvidedFile.part(among: [.fileURL]) == .address)
    #expect(ProvidedFile.part(among: [.fileURL, .utf8PlainText]) == .address)
    #expect(ProvidedFile.part(among: [.fileURL, .png]) == .content(.png))
  }

  @Test func shouldRefuseWhatItCannotRead() {
    #expect(ProvidedFile.part(among: [.data]) == nil)
    #expect(ProvidedWords(NSItemProvider()) == nil)
  }
}
