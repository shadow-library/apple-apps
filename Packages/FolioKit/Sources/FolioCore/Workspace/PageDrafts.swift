import ShadowCore

/// What a new page begins with.
public struct PageDraft: Sendable, Hashable {
  public var title: String
  public var icon: PageIcon?
  public var cover: PageCover?
  public var summary: String
  public var layout: PageLayout
  public var blocks: [BlockBranch]

  public init(title: String = "", icon: PageIcon? = nil, cover: PageCover? = nil, summary: String = "", layout: PageLayout = PageLayout(), blocks: [BlockBranch] = []) {
    self.title = title
    self.icon = icon
    self.cover = cover
    self.summary = summary
    self.layout = layout
    self.blocks = blocks
  }
}

/// What a new database begins with: one table that shows the name of each row, and the columns asked for.
public struct DatabaseDraft: Sendable, Hashable {
  /// The words of the columns most lists need: a status with three choices and a date.
  public struct Starter: Sendable, Hashable {
    public var status: String
    public var todo: String
    public var active: String
    public var done: String
    public var date: String

    public init(status: String = "Status", todo: String = "To do", active: String = "In progress", done: String = "Done", date: String = "Date") {
      self.status = status
      self.todo = todo
      self.active = active
      self.done = done
      self.date = date
    }
  }

  public var title: String
  public var icon: PageIcon?
  public var summary: String
  public var viewName: String
  /// Nil makes a database with names only.
  public var starter: Starter?

  public init(title: String = "", icon: PageIcon? = nil, summary: String = "", viewName: String = "Table", starter: Starter? = nil) {
    self.title = title
    self.icon = icon
    self.summary = summary
    self.viewName = viewName
    self.starter = starter
  }

  func content(of database: PageID, at moment: EditMoment) -> DatabaseContent {
    var content = DatabaseContent()
    var columns = [ViewColumn(.title)]
    if let starter {
      let ranks = Rank.between(nil, nil, count: 3) ?? []
      let status = PropertyRecord(id: moment.newID(), database: database, name: starter.status, type: .status, rank: ranks[0])
      let date = PropertyRecord(id: moment.newID(), database: database, name: starter.date, type: .date, rank: ranks[1])
      let choices: [(name: String, color: FolioColor, group: StatusGroup)] = [(starter.todo, .gray, .todo), (starter.active, .blue, .active), (starter.done, .green, .done)]
      content.properties = [status, date]
      content.options = zip(choices, ranks).map { choice, rank in
        OptionRecord(id: moment.newID(), property: status.id, name: choice.name, color: choice.color, group: choice.group, rank: rank)
      }
      columns += [ViewColumn(.property(status.id)), ViewColumn(.property(date.id))]
    }
    content.views = [ViewRecord(id: moment.newID(), database: database, name: viewName, layout: .table, columns: columns, rank: .first)]
    return content
  }
}

public struct CreatedPage: Sendable, Hashable {
  public let page: PageID
  /// The block that shows it in its parent's body, when one was asked for.
  public let link: BlockID?
  /// A new database's view.
  public let view: ViewID?
}

enum PageTitle {
  /// A title is one line; everything else the owner typed stays as it is.
  static func oneLine(_ text: String) -> String {
    guard text.unicodeScalars.contains(where: isBreak) else { return text }
    return text.split(whereSeparator: { $0.unicodeScalars.contains(where: isBreak) }).joined(separator: " ")
  }

  private static func isBreak(_ scalar: Unicode.Scalar) -> Bool {
    scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .lineSeparator || scalar.properties.generalCategory == .paragraphSeparator
  }
}
