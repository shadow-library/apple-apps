import FolioCore
import Foundation
import ShadowAppShell
import Synchronization
import Testing

@testable import Folio

@Suite("Attachments", TestTimeLimit.quick)
@MainActor
struct AttachmentIntakeTests {
  private let one = Block(.paragraph, "One")
  private let two = Block(.paragraph, "Two")

  /// Keeps nothing, and answers as the name of the file says.
  private func intake() -> AttachmentIntake {
    AttachmentIntake { source, _ in
      guard case .file(let url) = source else { throw CocoaError(.fileReadUnknown) }
      let name = url.lastPathComponent
      if name.hasPrefix("Large") { throw AttachmentRefusal.tooLarge(name: name) }
      return name.hasSuffix("png") ? await BlockFiles.picture(name) : await BlockFiles.document(name)
    }
  }

  private func files(_ names: String...) -> [IncomingFile] { names.map { .file(URL(filePath: "/tmp/\($0)")) } }

  private func names(_ bench: EditorBench) -> [String] {
    bench.model.rows.compactMap { bench.model.editor.tree[$0.id] }.map { $0.attributes.file.map { "\($0.name)" } ?? $0.text.plain }
  }

  @Test func shouldPutFilesInTheirOrderAfterABlock() async throws {
    let bench = try await EditorBench([one, two])
    try await bench.open()
    let intake = intake()
    intake.take(files("A.png", "B.pdf", "C.png"), into: bench.model, at: .after(one.id))
    #expect(intake.progress == AttachmentIntake.Progress(done: 0, total: 3))
    try await bench.until { intake.progress == nil }
    #expect(names(bench) == ["One", "A.png", "B.pdf", "C.png", "Two"])
    let types = bench.model.rows.compactMap { bench.model.editor.tree[$0.id]?.type }
    #expect(types == [.known(.paragraph), .known(.image), .known(.file), .known(.image), .known(.paragraph)])
    #expect(intake.problems.isEmpty)
    bench.model.undo()
    #expect(names(bench) == ["One", "Two"])
  }

  @Test func shouldAddTheRestWhenOneFileIsTooLarge() async throws {
    let bench = try await EditorBench([one])
    try await bench.open()
    let intake = intake()
    intake.take(files("Large.mov", "A.png", "Large.zip"), into: bench.model, at: .after(nil))
    try await bench.until { intake.progress == nil }
    #expect(names(bench) == ["One", "A.png"])
    #expect(intake.problems == [.refused(.tooLarge(name: "Large.mov")), .refused(.tooLarge(name: "Large.zip"))])
    #expect(intake.problems.presented?.detail?.split(separator: "\n").count == 2)
  }

  @Test func shouldTakeWhatIsChosenMeanwhileAfterwards() async throws {
    let bench = try await EditorBench([one])
    try await bench.open()
    let intake = intake()
    intake.take(files("A.png"), into: bench.model, at: .after(nil))
    intake.take(files("B.png", "C.png"), into: bench.model, at: .after(nil))
    #expect(intake.progress?.total == 3)
    try await bench.until { intake.progress == nil }
    #expect(names(bench) == ["One", "A.png", "B.png", "C.png"])
  }

  @Test func shouldAddNothingOnceItIsStopped() async throws {
    let bench = try await EditorBench([one])
    try await bench.open()
    let started = Mutex(0)
    let intake = AttachmentIntake { _, _ in
      started.withLock { $0 += 1 }
      try await Task.sleep(for: .seconds(60))
      return await BlockFiles.document()
    }
    intake.take(files("A.pdf", "B.pdf"), into: bench.model, at: .after(nil))
    intake.take(files("C.pdf"), into: bench.model, at: .after(nil))
    try await bench.until { started.withLock { $0 } == 1 }
    intake.stop()
    try await bench.until { intake.progress == nil }
    #expect(names(bench) == ["One"])
    #expect(intake.problems.isEmpty)
    #expect(started.withLock { $0 } == 1)
  }

  @Test func shouldReplaceThePictureOfABlockAndKeepItsCaption() async throws {
    var image = Block(.image)
    image.attributes.file = BlockFiles.picture("Old.png")
    image.attributes.caption = RichText("The view")
    let bench = try await EditorBench([image])
    try await bench.open()
    let intake = intake()
    intake.take(files("New.png"), into: bench.model, at: .replacing(image.id))
    try await bench.until { intake.progress == nil }
    let block = try #require(bench.model.editor.tree[image.id])
    #expect(block.attributes.file?.name == "New.png")
    #expect(block.attributes.caption.plain == "The view")
  }

  @Test func shouldPutADroppedFileAtTheEndWhenItsPlaceIsGone() async throws {
    let bench = try await EditorBench([one, two])
    try await bench.open()
    let intake = intake()
    intake.take(files("A.png"), into: bench.model, at: .drop(DropTarget(one.id, .before)))
    bench.model.perform { $0.delete([one.id]) }
    try await bench.until { intake.progress == nil }
    #expect(names(bench) == ["Two", "A.png"])
  }

  @Test func shouldLeaveTheCaretWithWhoeverTypesOn() async throws {
    let bench = try await EditorBench([one, two])
    try await bench.open()
    bench.model.handle(.focused, at: .text(one.id), in: bench.view)
    bench.model.handle(.selected(3..<3), at: .text(one.id), in: bench.view)
    let intake = intake()
    intake.take(files("A.png"), into: bench.model, at: .after(one.id))
    bench.type("One mo", in: one.id)
    try await bench.until { intake.progress == nil }
    #expect(names(bench) == ["One mo", "A.png", "Two"])
    #expect(bench.model.selection == .caret(one.id, 6))
    #expect(bench.model.rows.allSatisfy { bench.model.block($0.id)?.caret == nil })
  }

  @Test func shouldTakeTheCaretAfterThePictureWhenTheOwnerWaited() async throws {
    let bench = try await EditorBench([one, two])
    try await bench.open()
    bench.model.handle(.focused, at: .text(one.id), in: bench.view)
    bench.model.handle(.selected(3..<3), at: .text(one.id), in: bench.view)
    let intake = intake()
    intake.take(files("A.png"), into: bench.model, at: .after(one.id))
    try await bench.until { intake.progress == nil }
    #expect(bench.model.selection == .caret(two.id, 0))
  }

  @Test func shouldKeepWordsThatAreComposedInTheLineAPictureWasChosenFor() async throws {
    let blank = Block(.paragraph)
    let bench = try await EditorBench([blank])
    try await bench.open()
    let text = TextBench(isFocused: false)
    text.page = { event, _ in bench.model.handle(event, at: .text(blank.id), in: bench.view) }
    text.surface.takeKeyboard()
    let intake = intake()
    intake.take(files("A.png"), into: bench.model, at: .after(blank.id))
    text.surface.isComposing = true
    text.surface.enter("ni", over: 0..<0)
    try await bench.until { intake.progress == nil }
    #expect(names(bench) == ["ni", "A.png", ""])
    #expect(bench.model.selection == .caret(blank.id, 2) && bench.model.block(blank.id)?.caret == nil)
  }

  @Test func shouldNotTakeFilesIntoAPageThatIsNotOpen() async throws {
    let bench = try await EditorBench([one])
    let intake = intake()
    intake.take(files("A.png"), into: bench.model, at: .after(nil))
    #expect(intake.progress == nil)
  }
}
