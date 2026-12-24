import Foundation

nonisolated enum TextBlockAccessibilityID {
  /// The bars that offer the same things, each with ids of its own.
  enum Bar: String, CaseIterable {
    case floating = "folio.text.format-bar"
    case touch = "folio.text.keyboard-bar"
    case link = "folio.text.link-bar"

    func id(_ element: String) -> String { "\(rawValue).\(element)" }

    fileprivate var elements: [String] {
      let format = ["turn-into", "bold", "italic", "underline", "strikethrough", "code", "color", "link"]
      return switch self {
      case .floating: format
      case .touch: format + ["add-block", "outdent", "indent", "move-up", "move-down", "undo", "redo", "hide-keyboard"]
      case .link: ["address", "open", "edit", "copy", "remove"]
      }
    }
  }

  static let linkAddress = Bar.link.id("address")
  static let linkEditorAddress = "folio.text.link-editor.address"
  static let linkEditorTitle = "folio.text.link-editor.title"
  static let linkEditorProblem = "folio.text.link-editor.problem"
  static let linkEditorOpen = "folio.text.link-editor.open"
  static let linkEditorCopy = "folio.text.link-editor.copy"
  static let linkEditorRemove = "folio.text.link-editor.remove"
  static let linkEditorCancel = "folio.text.link-editor.cancel"
  static let linkEditorDone = "folio.text.link-editor.done"
  static let dateEditorCancel = "folio.text.date-editor.cancel"
  static let dateEditorDone = "folio.text.date-editor.done"
  static let openLinkConfirm = "folio.text.open-link.confirm"
  static let openLinkCancel = "folio.text.open-link.cancel"

  /// A line of the menu at the caret: the id of a block command, `date.today`, `create`, or `page.` and the page's own id.
  static func menuRow(_ key: String) -> String { "folio.text.menu.item.row.\(rowKey(key))" }
  static func linkEditorPage(_ key: String) -> String { "folio.text.link-editor.page.row.\(rowKey(key))" }

  static let fixed: [String] =
    [
      linkEditorAddress, linkEditorTitle, linkEditorProblem, linkEditorOpen, linkEditorCopy, linkEditorRemove, linkEditorCancel, linkEditorDone, dateEditorCancel, dateEditorDone,
      openLinkConfirm, openLinkCancel,
    ] + Bar.allCases.flatMap { bar in bar.elements.map(bar.id) }

  /// The keys are words of this app and never the owner's.
  private static func rowKey(_ key: String) -> String { key.lowercased().replacing("_", with: "-").replacing(".", with: "-") }
}
