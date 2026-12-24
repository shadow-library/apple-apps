import ShadowCore

public enum TemplateVariant: String, CaseIterable, Hashable, Sendable {
  case page
  case database
  /// Blocks to put into a page, as a copy or as a synced block that shows the template's own.
  case block
}

/// A template's content is a page of its own, `root`, whose container is the template, so it is edited, synced and kept in versions like any other.
public struct TemplateRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = TemplateScope

  public static let kind = FolioKind.template

  public internal(set) var id: TemplateID
  public let variant: StoredChoice<TemplateVariant>
  public internal(set) var root: PageID
  /// The database whose new rows it makes; nil for a template offered everywhere.
  public var database: PageID?
  public var name: String
  var keptIcon: Kept<PageIcon>
  public var summary: String
  public var form: [FormField]
  public var recurrence: RecurrenceRule?
  /// Where a page it makes by itself goes; nil is the top of the workspace.
  public var destination: PageID?
  public var rank: Rank

  /// Nil for one of a kind only a newer build knows, which stays until another is set.
  public var icon: PageIcon? {
    get { keptIcon.value }
    set { keptIcon.value = newValue }
  }

  public var hasUnknownIcon: Bool { keptIcon.isUnknown }

  public init(
    id: TemplateID, variant: TemplateVariant, root: PageID, database: PageID? = nil, name: String, icon: PageIcon? = nil, summary: String = "", form: [FormField] = [],
    recurrence: RecurrenceRule? = nil, destination: PageID? = nil, rank: Rank
  ) {
    self.id = id
    self.variant = .known(variant)
    self.root = root
    self.database = database
    self.name = name
    keptIcon = Kept(icon)
    self.summary = summary
    self.form = form
    self.recurrence = recurrence
    self.destination = destination
    self.rank = rank
  }

  public init(id: TemplateID, reading reader: FolioMemberReader<TemplateField>) throws(FolioUnreadable) {
    self.id = id
    variant = try reader.required(.variant)
    root = try reader.required(.root)
    database = try reader.optional(.database)
    name = try reader.optional(.name) ?? ""
    keptIcon = reader.kept(.icon)
    summary = try reader.optional(.summary) ?? ""
    form = try reader.optional(.form) ?? []
    recurrence = try reader.optional(.recurrence)
    destination = try reader.optional(.destination)
    rank = try reader.required(.rank)
  }

  public var members: FolioMembers<TemplateField> {
    var members = FolioMembers<TemplateField>()
    members.put(.variant, variant)
    members.put(.root, root)
    members.put(.database, database)
    members.put(.name, name)
    members.put(.icon, keptIcon)
    members.put(.summary, summary.isEmpty ? nil : summary)
    members.put(.form, form.isEmpty ? nil : form)
    members.put(.recurrence, recurrence)
    members.put(.destination, destination)
    members.put(.rank, rank)
    return members
  }
}
