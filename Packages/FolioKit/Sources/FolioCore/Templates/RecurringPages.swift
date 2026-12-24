/// What each template that repeats made last and makes next. Observe `template` and `page`, and load again when the day turns.
public struct RecurringPages: Sendable, Equatable {
  public struct Item: Sendable, Equatable, Identifiable {
    public let template: TemplateSummary
    /// The last day a page was due on; nil before the first one, and for a rule only a newer build knows.
    public let day: CivilDate?
    /// The page of that day; nil when it is not made yet, in the trash or deleted.
    public let page: PageRecord?
    /// Nil when the rule has ended, is paused or is one only a newer build knows.
    public let next: CivilDate?

    public var id: TemplateID { template.id }
  }

  /// In the order of the templates, those of databases included.
  public let items: [Item]

  public static func load(on today: CivilDate, in reads: IndexReads) throws(FolioError) -> RecurringPages {
    var items = [Item]()
    for template in try reads.templates() {
      guard let rule = template.recurrence else { continue }
      // A pause leaves what was made before it.
      var unpaused = rule
      unpaused.isPaused = false
      let day = unpaused.latest(onOrBefore: today)
      var page: PageRecord?
      if let day {
        let id = TemplateIDs.page(of: template.id, on: day)
        if try reads.isLive(id) { page = try reads.page(id) }
      }
      items.append(Item(template: TemplateSummary(template), day: day, page: page, next: rule.next(after: today)))
    }
    return RecurringPages(items: items)
  }
}
