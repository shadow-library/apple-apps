extension RowPatch {
  /// Two changes as one, for something the owner did once that took several writes. Undoing it takes back the later one first.
  public static func + (first: RowPatch, second: RowPatch) -> RowPatch {
    var joined = first
    joined.entries += second.entries
    return joined
  }
}
