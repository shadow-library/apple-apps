import FolioCore
import ShadowSync

/// Files as blocks name them, with nothing behind them.
enum BlockFiles {
  static func picture(_ name: String = "Photo.png", width: Int? = 1200, height: Int? = 800) -> FileReference {
    FileReference(blob: BlobID.random(), name: name, type: "public.png", bytes: 2048, width: width, height: height)
  }

  static func document(_ name: String = "Notes.pdf") -> FileReference {
    FileReference(blob: BlobID.random(), name: name, type: "com.adobe.pdf", bytes: 4096)
  }
}
