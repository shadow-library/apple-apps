/// What a list, a path or a link shows of a page.
public struct PageSummary: Sendable, Hashable, Identifiable {
  public let id: PageID
  public let variant: StoredChoice<PageVariant>
  public let title: String
  public let icon: PageIcon?
  public let isRow: Bool
  public let isLocked: Bool

  public init(id: PageID, variant: StoredChoice<PageVariant> = .known(.page), title: String, icon: PageIcon? = nil, isRow: Bool = false, isLocked: Bool = false) {
    self.id = id
    self.variant = variant
    self.title = title
    self.icon = icon
    self.isRow = isRow
    self.isLocked = isLocked
  }

  public init(_ page: PageRecord) {
    self.init(id: page.id, variant: page.variant, title: page.title, icon: page.icon, isRow: page.place.container.isDatabase, isLocked: page.isLocked)
  }
}

/// Whether a page is among the owner's pages, and if not, why.
public enum PageStanding: Sendable, Hashable {
  case live
  /// In the trash, by itself or through the nearest trashed page it is inside.
  case trashed(through: PageID)
  /// Part of a template's content.
  case template(TemplateID)
  /// Deleted for good, or not arrived yet.
  case absent

  public var isTrashed: Bool {
    if case .trashed = self { true } else { false }
  }
}

extension PageContainer {
  public var isDatabase: Bool {
    if case .database = self { true } else { false }
  }

  var isTemplate: Bool {
    if case .template = self { true } else { false }
  }
}
