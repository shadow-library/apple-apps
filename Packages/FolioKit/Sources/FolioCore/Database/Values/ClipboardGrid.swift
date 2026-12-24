import Foundation

/// Rows of cells as spreadsheets put them on the clipboard: tabs between cells, a line for each row, and quotes around a cell that holds either.
public enum ClipboardGrid {
  public static func rows(in text: String) -> [[String]] {
    var rows = [[String]]()
    var row = [String]()
    var cell = ""
    var isQuoted = false
    var isClosed = false
    // A return with its line feed is one character here.
    let characters = Array(text)
    for (index, character) in characters.enumerated() {
      if isQuoted {
        guard character == "\"" else {
          cell.append(character)
          continue
        }
        if index + 1 < characters.count, characters[index + 1] == "\"", !isClosed {
          isClosed = true
        } else if isClosed {
          cell.append("\"")
          isClosed = false
        } else {
          isQuoted = false
        }
      } else if character == "\t" {
        row.append(cell)
        cell = ""
      } else if character.isNewline {
        rows.append(row + [cell])
        (row, cell) = ([], "")
      } else if character == "\"", cell.isEmpty, closes(characters, from: index + 1) {
        isQuoted = true
      } else {
        cell.append(character)
      }
    }
    if !cell.isEmpty || !row.isEmpty { rows.append(row + [cell]) }
    while let last = rows.last, last.allSatisfy(\.isEmpty) { rows.removeLast() }
    return rows
  }

  public static func text(of rows: [[String]]) -> String {
    rows.map { row in
      row.map { cell in cell.contains { $0 == "\t" || $0.isNewline } || cell.hasPrefix("\"") ? "\"" + cell.replacing("\"", with: "\"\"") + "\"" : cell }.joined(separator: "\t")
    }.joined(separator: "\n")
  }

  /// Whether a quote that opens a cell is closed right before the cell ends; one that is not is part of the words.
  private static func closes(_ characters: [Character], from start: Int) -> Bool {
    var index = start
    while index < characters.count {
      if characters[index] == "\"" {
        guard index + 1 < characters.count, characters[index + 1] == "\"" else {
          return index + 1 == characters.count || characters[index + 1] == "\t" || characters[index + 1].isNewline
        }
        index += 1
      }
      index += 1
    }
    return false
  }
}
