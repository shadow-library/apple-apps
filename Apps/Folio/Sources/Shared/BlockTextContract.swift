import CoreGraphics
import FolioCore
import Foundation

/// How the words of one text block are set. Everything a text view needs to know about the page around it is in here.
nonisolated struct BlockTextStyle: Hashable {
  enum Role: Hashable {
    case body
    case heading(Int)
    case quote, code, caption, cell, headerCell
  }

  var role: Role = .body
  var font: PageFont = .sans
  var isSmall = false
  /// The color of the whole block; a span's own color wins.
  var color: FolioColor?
  /// A finished to-do: struck through and quiet.
  var isDone = false
  var placeholder: String?
  /// What find in page marks here.
  var matches = BlockTextMatches()
}

/// The places in one text that find in page found, in UTF-16 offsets, and the one the owner is at. They are worked out anew a moment after the text changes, so a view
/// leaves out what is past its end.
nonisolated struct BlockTextMatches: Hashable {
  var ranges: [Range<Int>] = []
  var current: Range<Int>?
}

/// Where the page wants the caret. A new token asks again, even for the same place.
nonisolated struct BlockTextFocus: Hashable {
  enum Place: Hashable {
    /// UTF-16 offsets into the block's text.
    case range(Range<Int>)
    /// Coming from the block above or below: the line nearest to it, as close to this distance from the leading edge as its words allow.
    case firstLine(x: CGFloat)
    case lastLine(x: CGFloat)
    /// The range, with a dialog of the text itself open for it: what a menu asks for by itself.
    case dialog(BlockTextDialog, Range<Int>)
  }

  var place: Place
  var token: Int
  /// The style of what is typed next there, when a menu changed it at the caret; nil leaves it to the words around the caret, or
  /// to what was asked for in the text itself at the same place.
  var typing: InlineStyle?
}

/// What a text block can ask the owner beside its own words.
nonisolated enum BlockTextDialog: Hashable {
  /// The address and the words of a link.
  case link
  /// A page to mention.
  case page
  case date
}

/// What pasting or dropping onto text brought, best form first; what becomes of it is for the page to say.
nonisolated enum PastedContent: Hashable {
  case blocks([BlockBranch])
  case url(URL)
  case image(Data, type: String)
  case files([URL])
  /// Handed over by another app, and still on their way.
  case provided(ProvidedFiles)
  /// Words only, when the owner asked for them without their style.
  case plain(String)
}

/// Everything a text block reports. Offsets are UTF-16 and refer to the text as of the last `changed`.
nonisolated enum BlockTextEvent {
  /// After each change, never while an input method is still composing, with the text it was made in.
  case changed(RichText, from: RichText, selection: Range<Int>)
  case selected(Range<Int>)
  /// An input method starts and ends composing. The page takes up nothing from elsewhere meanwhile.
  case composing(Bool)
  case focused
  case blurred
  /// The caret is where the page asked for it with this token.
  case placed(Int)
  case returned(Range<Int>)
  case backspaceAtStart
  case deleteAtEnd
  case tab(backward: Bool)
  case escape
  case leaveUp(x: CGFloat)
  case leaveDown(x: CGFloat)
  case leaveBackward
  case leaveForward
  /// Command-A when everything in the block is selected already.
  case selectAll
  case command(EditorCommand)
  case restyle(Range<Int>, InlineStyleChange)
  case paste(PastedContent, replacing: Range<Int>)
  /// A command chosen from the slash menu, by its stable id; the range holds the slash and what was typed after it.
  case slash(String, trigger: Range<Int>)
  case mention(InlineTarget, label: String, trigger: Range<Int>)
  case open(InlineTarget)
}

/// One change to the style of a range, or of what is typed next when the range is empty.
nonisolated enum InlineStyleChange: Hashable {
  case toggle(TextMarks)
  case color(FolioColor?)
  case highlight(FolioColor?)
  case link(InlineTarget?)
  /// No marks and no colors. A link stays.
  case clear
}

/// The page's undo, handed to every text view so that the Edit menu, shake and the three-finger gestures act on the page and not on one block.
struct BlockTextUndo {
  let canUndo: () -> Bool
  let canRedo: () -> Bool
  let undo: () -> Void
  let redo: () -> Void
  /// What the Edit menu adds to Undo and to Redo.
  var undoName: () -> LocalizedStringResource? = { nil }
  var redoName: () -> LocalizedStringResource? = { nil }
}
