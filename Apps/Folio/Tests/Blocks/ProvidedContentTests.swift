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

  private nonisolated final class Dragged: NSItemProvider {
    private let types: [String]

    init(_ types: [UTType]) {
      self.types = types.map(\.identifier)
      super.init()
    }

    override var registeredTypeIdentifiers: [String] { types }
  }

  @Test("should tell a file from a sentence that is dragged out of another app")
  func shouldTellAFileFromASentence() {
    #expect(ProvidedFile.isFile(Dragged([.pdf])))
    #expect(ProvidedFile.isFile(Dragged([.fileURL])))
    #expect(!ProvidedFile.isFile(Dragged([.html, .utf8PlainText])))
    #expect(!ProvidedFile.isFile(Dragged([.utf8PlainText])))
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
