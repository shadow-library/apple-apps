import Foundation
import ShadowText

/// How a chapter's text places one of the novel's images: `![caption](image:<key>)`, where the key is the `ImageRecord`'s.
public enum ImageMarkup {
  private static let scheme = "image:"
  private static let placed = ProseRegex.literal(#"!\[((?:\\.|[^\]\\\n])*)\]\(image:([A-Za-z0-9-]+)(?:[ \t]+"[^"\n]*")?\)"#, "g")

  public static func target(of image: String) -> String { scheme + image }

  public static func image(fromTarget target: String) -> String? {
    target.hasPrefix(scheme) ? String(target.dropFirst(scheme.count)) : nil
  }

  public static func markdown(for record: ImageRecord) -> String {
    markdown(caption: escaped(record.caption ?? ""), target: target(of: record.image))
  }

  public static func images(in markdown: String) -> [String] {
    markdown.jsMatchAll(placed).compactMap { $0.groups[1] }
  }

  public static func removing(from markdown: String) -> String {
    rewriting(markdown) { _, _ in nil }
  }

  /// Each placed image becomes what `replacement` answers for it, or goes, with its line when nothing else is on it.
  static func rewriting(_ markdown: String, _ replacement: (_ image: String, _ caption: String) -> String?) -> String {
    guard markdown.contains("](\(scheme)") else { return markdown }
    var lines = [String]()
    var dropped = false
    for line in markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
      let rewritten = line.jsReplace(placed) { replacement($0.groups[1] ?? "", $0.groups[0] ?? "") ?? "" }
      if rewritten != line, rewritten.jsTrim().isEmpty {
        dropped = true
        continue
      }
      if dropped, line.jsTrim().isEmpty, lines.last?.jsTrim().isEmpty != false { continue }
      dropped = false
      lines.append(rewritten)
    }
    return lines.joined(separator: "\n")
  }

  static func markdown(caption: String, target: String) -> String { "![\(caption)](\(target))" }

  static func escaped(_ caption: String) -> String {
    caption.split(whereSeparator: \.isWhitespace).joined(separator: " ").reduce(into: "") { text, character in
      if "\\[]".contains(character) { text.append("\\") }
      text.append(character)
    }
  }
}
