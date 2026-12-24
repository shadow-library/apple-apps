import FolioCore

/// Which heading the owner is reading under.
nonisolated enum OutlinePosition {
  /// The last heading on a line at or above the first one on screen. `lines` names the line that shows each heading, in reading order; one inside something folded
  /// shows on none.
  static func current(_ lines: [(heading: BlockID, line: BlockID?)], in rows: [BlockID], top: BlockID?) -> BlockID? {
    guard let top, let position = rows.firstIndex(of: top) else { return nil }
    let above = Set(rows[...position])
    return lines.last { $0.line.map(above.contains) ?? false }?.heading
  }
}
