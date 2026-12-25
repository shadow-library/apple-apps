import Foundation
import ShadowText

public enum Manuscript {
  /// The manuscript is one text file, so the images its chapters place stay behind.
  public static func markdown(of chapters: [ExportChapter]) -> String {
    chapters.sorted { $0.number < $1.number }.map { "# \(heading(of: $0))\n\n\(ImageMarkup.removing(from: $0.content))" }.joined(separator: "\n\n---\n\n")
  }

  static func heading(of chapter: ExportChapter) -> String {
    guard let title = chapter.title, !title.jsTrim().isEmpty else { return "Chapter \(chapter.number)" }
    return title
  }
}
