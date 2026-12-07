import Foundation

public enum Manuscript {
  public static func markdown(of chapters: [ExportChapter]) -> String {
    chapters.sorted { $0.number < $1.number }.map { "# \($0.title ?? "Chapter \($0.number)")\n\n\($0.content)" }.joined(separator: "\n\n---\n\n")
  }
}
