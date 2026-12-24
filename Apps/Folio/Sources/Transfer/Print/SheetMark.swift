import CoreGraphics
import FolioCore
import ShadowSync

/// Something that is drawn on a sheet, or something about a place on it. Frames count from the top left corner of the room for words, downwards.
nonisolated struct SheetMark: Hashable, Sendable {
  enum Shape: Hashable, Sendable {
    case line(PrintParagraph, PrintLine)
    case ground(PrintInk, radius: CGFloat)
    case border(PrintInk, radius: CGFloat)
    /// `offset` is how far down the visible band sits, in thousandths; nil shows all of the picture.
    case picture(BlobID, name: String, offset: Int?, radius: CGFloat)
    case symbol(String, PrintInk)
    case emoji(String)
    case bullet(level: Int, PrintInk)
    case checkbox(isOn: Bool)
    /// The sign of an open toggle.
    case disclosure(PrintInk)
    /// The number of the sheet that a place of the document is on.
    case number(of: PrintPlace, PrintFace, PrintInk, side: PrintParagraph.Side)
    case link(PrintLink)
    case place(PrintPlace)
  }

  var frame: CGRect
  let shape: Shape

  init(_ shape: Shape, _ frame: CGRect) {
    self.shape = shape
    self.frame = frame
  }

  func moved(down distance: CGFloat) -> SheetMark {
    var mark = self
    mark.frame.origin.y += distance
    return mark
  }
}
