import Foundation

public enum Manuscript {
  /// The manuscript is one text file, so the images its chapters place stay behind.
  public static func markdown(of chapters: [ExportChapter]) -> String {
    chapters.sorted { $0.number < $1.number }.map { "# \($0.title ?? "Chapter \($0.number)")\n\n\(ImageMarkup.removing(from: $0.content))" }.joined(separator: "\n\n---\n\n")
  }
}
