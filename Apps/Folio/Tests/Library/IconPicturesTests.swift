import Foundation
import Testing
import UniformTypeIdentifiers

@testable import Folio

@Suite("Pictures for icons", TestTimeLimit.quick)
@MainActor
struct IconPicturesTests {
  @Test func shouldKeepAPictureThatArrivesAfterItsPanelClosed() async throws {
    let pictures = IconPictures()
    var kept: [Int] = []
    pictures.choose(\.isChoosingFile) { kept.append($0.width) }
    #expect(pictures.isChoosingFile && !pictures.isChoosingPhoto)
    pictures.isChoosingFile = false
    pictures.take { IconPicture(data: Data(), type: .png, width: 12, height: 8) }
    try await LibraryBench.until { !pictures.work.isBusy }
    #expect(kept == [12] && pictures.work.failure == nil)
  }

  @Test func shouldSayThatAPictureCannotBeRead() async throws {
    let pictures = IconPictures()
    pictures.choose(\.isChoosingPhoto) { _ in Issue.record("There is nothing to keep.") }
    pictures.take { nil }
    try await LibraryBench.until { !pictures.work.isBusy }
    #expect(pictures.work.failure != nil)
  }
}
