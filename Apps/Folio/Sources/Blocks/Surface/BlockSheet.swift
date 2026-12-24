import FolioCore

/// A question about blocks that takes a sheet.
nonisolated enum BlockSheet: Hashable, Identifiable {
  /// A web bookmark: a new one, or the block to change.
  case address(BlockID?)
  case page(PagePurpose)
  case date
  case icon(BlockID)
  /// A new section with a condition, or the one to change.
  case condition(BlockID?)
  case reusable
  case save([BlockID])
  /// The address behind the selected words.
  case textLink

  enum PagePurpose: Hashable {
    case link, database, mention
    case move([BlockID])
  }

  var id: Self { self }
}
