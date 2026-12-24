import ShadowCore

/// The columns of a board. A database without anything to group by has one column with every row.
public struct BoardLayout: Sendable, Equatable {
  public let columns: [RowGroup]
  /// Columns taken off the board, for the list that brings them back.
  public let hidden: [RowGroup]

  public init(_ snapshot: DatabaseSnapshot) {
    let everything = RowGroup(key: .none, rows: snapshot.rows, calculations: snapshot.calculations, isHidden: false)
    let groups = snapshot.grouping == nil ? [everything] : snapshot.groups
    columns = groups.filter { !$0.isHidden }
    hidden = groups.filter(\.isHidden)
  }
}

/// The picture at the top of a card.
public enum CardPicture: Hashable, Sendable {
  case cover(PageCover)
  case file(FileReference)
}

extension FileReference {
  private static let pictureTypes: Set<String> = [
    "public.image", "public.png", "public.jpeg", "public.heic", "public.heif", "public.tiff", "public.svg-image", "public.avif", "com.compuserve.gif", "org.webmproject.webp",
    "com.microsoft.bmp",
  ]

  var isCardPicture: Bool { width != nil || Self.pictureTypes.contains(type) }
}

extension DatabaseSnapshot {
  /// What a card or a list line says beside its title: the shown fields a row has something in.
  public func cardFields(of row: DatabaseRow) -> [DatabaseField] {
    columns.filter { field in field.key != .title && !row[field.key].isEmpty && row[field.key] != .flag(false) }
  }

  /// `previews` are needed only by a view that shows content.
  public func picture(of row: DatabaseRow, previews: RowPreviews? = nil) -> CardPicture? {
    switch view.options.preview {
    case .none: return nil
    case .cover: return row.cover.map { .cover($0) }
    case .content: return previews?[row.id]?.picture.map { .file($0) }
    case .files(let property):
      guard case .files(let files) = row[.property(property)] else { return nil }
      return files.first(where: \.isCardPicture).map { .file($0) }
    }
  }

  /// A group's heading; nil for the rows without a value and for a status part, which the app names.
  public func title(of group: RowGroup.Key, in text: ValueText) -> String? { text.string(for: group, in: grouping.flatMap { field($0.field) }) }

  public func color(of group: RowGroup.Key) -> FolioColor? {
    switch group {
    case .option(let id): lookup.option(id)?.color
    case .tag(let id): lookup.tag(id)?.color
    default: nil
    }
  }
}
