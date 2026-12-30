import Foundation
import ReaderCore
import Testing
import UniformTypeIdentifiers

@testable import Reader

@MainActor
@Suite("Picture file", TestTimeLimit.quick)
struct PictureFileTests {
  private static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])

  @Test(
    "should name a picture by its caption, with no sign a file name cannot hold",
    arguments: [
      ("The quay at dawn", "The quay at dawn.png"), ("Mara/Tam: the gale", "Mara-Tam- the gale.png"), ("..hidden", "hidden.png"), (" ", "Picture.png"),
    ])
  func shouldName(label: String, expected: String) {
    #expect(PictureFile(data: Self.png, label: label).name == expected)
  }

  @Test("should share the very bytes it was given")
  func shouldShare() async throws {
    let file = PictureFile(data: Self.png, label: "The quay")
    let shared = try await file.writeForSharing()
    defer { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) }
    #expect(file.type == .png && shared.lastPathComponent == "The quay.png")
    #expect(try Data(contentsOf: shared) == Self.png)
  }

  @Test("should save a chapter's picture as it was downloaded")
  func shouldKeepTheData() throws {
    let data = try #require(try ReaderUITestRichNovel.package().images.last).data
    let image = try #require(ChapterImages.image(from: data))
    #expect(FittedImageAttachment(image: image, data: data, label: "The quay").file.data == data)
  }
}
