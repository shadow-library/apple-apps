import Foundation

/// Tab in a block of code moves its lines to the right, and Shift-Tab back.
nonisolated enum CodeIndent {
  static let width = 2

  /// One stretch of the code to replace, and the selection afterwards. Nil when nothing would change.
  static func edit(_ code: String, _ selection: Range<Int>, isBackward: Bool) -> (range: Range<Int>, words: String, selection: Range<Int>)? {
    let units = Array(code.utf16)
    let selected = selection.clamped(to: 0..<units.count)
    let newline: UInt16 = 0x0A
    let holdsLines = units[selected].contains(newline)
    guard isBackward || holdsLines else {
      let words = String(repeating: " ", count: width)
      return (selected, words, selected.lowerBound + width..<selected.lowerBound + width)
    }
    let start = units[..<selected.lowerBound].lastIndex(of: newline).map { $0 + 1 } ?? 0
    // A selection that ends at the start of a line does not hold that line.
    let last = selected.isEmpty || units[selected.upperBound - 1] != newline ? selected.upperBound : selected.upperBound - 1
    let end = units[last...].firstIndex(of: newline) ?? units.count
    var (lines, moved, movedFirst) = ([String](), 0, 0)
    for (index, line) in units[start..<end].split(separator: newline, omittingEmptySubsequences: false).enumerated() {
      let words = String(decoding: line, as: UTF16.self)
      let changed = isBackward ? outdented(words) : line.isEmpty ? "" : String(repeating: " ", count: width) + words
      let step = changed.utf16.count - line.count
      moved += step
      if index == 0 { movedFirst = step }
      lines.append(changed)
    }
    guard moved != 0 else { return nil }
    let lower = max(selected.lowerBound + movedFirst, start)
    return (start..<end, lines.joined(separator: "\n"), lower..<max(selected.upperBound + moved, lower))
  }

  private static func outdented(_ line: String) -> String {
    if line.first == "\t" { return String(line.dropFirst()) }
    return String(line.dropFirst(min(line.prefix { $0 == " " }.count, width)))
  }
}
