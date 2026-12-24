import FolioCore
import Foundation

extension BlockTextController {
  var canPaste: Bool { isEditable && SystemPasteboard.canPaste }

  /// False when nothing is selected, and the pasteboard stays as it is.
  @discardableResult
  func copy() -> Bool {
    guard !selection.isEmpty else { return false }
    SystemPasteboard.write(ClipboardWords(text.slice(selection)))
    return true
  }

  func cut() {
    guard isEditable, copy() else { return }
    replace(selection, with: .empty)
  }

  func paste(isPlain: Bool) {
    guard isEditable, surface?.isComposing == false else { return }
    paste(SystemPasteboard.read(), isPlain: isPlain)
  }

  func paste(_ contents: ClipboardContents, isPlain: Bool) {
    guard !contents.isEmpty else { return }
    let (role, range, words) = (role, selection, text)
    if contents.isSmall {
      do {
        paste(try contents.content(for: role, overWords: !range.isEmpty, isPlain: isPlain), over: range)
      } catch {
        input.window?.failure = FolioErrors.presented(error, headline: Self.pasteHeadline)
      }
      return
    }
    // What is typed meanwhile comes after the words that are being pasted.
    KeyHandoff.shared.begin(self, for: .seconds(2))
    input.window?.perform(Self.pasteHeadline) { [weak self] in
      var isAnswered = false
      defer { if let self, !isAnswered, KeyHandoff.shared.isHolding(for: self) { KeyHandoff.shared.finish(self) } }
      let read = try await Self.read(contents, role, !range.isEmpty, isPlain)
      guard let self else { return }
      isAnswered = paste(read, over: text == words ? range : selection)
    }
  }

  func copy(_ url: URL) {
    hideBar()
    SystemPasteboard.write(url)
  }

  /// True when the page answers with another text or place for the caret, which what is typed next has to wait for.
  @discardableResult
  private func paste(_ content: PastedContent?, over range: Range<Int>) -> Bool {
    guard let content else { return false }
    switch content {
    case .blocks, .url, .plain:
      move(.paste(content, replacing: range))
      return true
    // They are read first, and the text stays as it is.
    case .image, .files, .provided:
      closeMenu()
      hideBar()
      emit(.paste(content, replacing: range))
      return false
    }
  }

  @concurrent
  private nonisolated static func read(_ contents: ClipboardContents, _ role: BlockTextStyle.Role, _ overWords: Bool, _ isPlain: Bool) async throws -> PastedContent? {
    try contents.content(for: role, overWords: overWords, isPlain: isPlain)
  }

  private nonisolated static let pasteHeadline: FolioErrors.Headline = { _ in String(localized: "This couldn’t be pasted.", table: "TextBlock") }
}
