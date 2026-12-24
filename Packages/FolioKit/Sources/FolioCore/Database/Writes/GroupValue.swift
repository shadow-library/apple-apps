import ShadowCore

/// The value that puts a row into a group, made from the one it has where that says more than the group: a date keeps its time and length, a row with several
/// options changes only the one it is dragged by.
enum GroupValue {
  static func cell(
    _ key: RowGroup.Key, of property: PropertyRecord, options: OptionList, from source: RowGroup.Key? = nil, current: CellValue? = nil, today: CivilDate
  ) throws(FolioError) -> CellValue? {
    let type = property.type.known
    switch key {
    case .none:
      switch (type, source) {
      case (.multiSelect, .option(let old)?): return .options(chosen(current, options).filter { $0 != old })
      case (.relation, .page(let old)?): return .relation(linked(current).filter { $0 != old })
      default: return nil
      }
    case .option(let id):
      guard type == .multiSelect else { return .option(id) }
      let old: OptionID? = if case .option(let old)? = source { old } else { nil }
      return .options(replacing(old, in: chosen(current, options), with: id))
    case .status(let group):
      if let id = chosen(current, options).first, let option = options[id], option.group ?? .todo == group { return .option(id) }
      guard let option = options.records.first(where: { $0.group ?? .todo == group }) else { throw .unknownOption(property.id) }
      return .option(option.id)
    case .flag(let flag): return .checkbox(flag)
    case .date(let day, let granularity):
      let date: DateValue? = if case .date(let date) = CellConversion.value(of: current, as: .date, options: options) { date } else { nil }
      return .date(self.date(date, in: day, granularity, today: today))
    case .page(let id):
      let old: PageID? = if case .page(let old)? = source { old } else { nil }
      return .relation(replacing(old, in: linked(current), with: id))
    case .tag: throw .invalidValue(property)
    case .number(let number): return .number(number)
    case .text(let text): return .text(RichText(text))
    }
  }

  /// The same date in a day, week, month or year that starts with `day`, at the same place in it as before. A row without a date gets today when that is in it.
  static func date(_ date: DateValue?, in day: CivilDate, _ granularity: DateGranularity, today: CivilDate) -> DateValue {
    let firstWeekday = day.isoWeekday
    func holds(_ other: CivilDate) -> Bool { granularity.start(of: other, firstWeekday: firstWeekday) == day }
    guard let date else { return DateValue(holds(today) ? today : day) }
    guard !holds(date.start) else { return date }
    let start =
      switch granularity {
      case .day: day
      case .week: day.adding(days: date.start.dayNumber - date.start.startOfWeek(firstWeekday: firstWeekday).dayNumber)
      case .month: day.adding(days: min(date.start.day, CivilDate.days(inMonth: day.month, of: day.year)) - 1)
      case .year: date.start.adding(months: 12 * (day.year - date.start.year))
      }
    return date.moved(to: start)
  }

  /// The options a cell names, deleted ones included.
  static func chosen(_ current: CellValue?, _ options: OptionList) -> [OptionID] {
    switch current {
    case .option(let id): return [id]
    case .options(let ids): return ids
    default:
      guard case .options(let ids) = CellConversion.value(of: current, as: .multiSelect, options: options) else { return [] }
      return ids
    }
  }

  private static func linked(_ current: CellValue?) -> [PageID] { if case .relation(let pages)? = current { pages } else { [] } }

  private static func replacing<Element: Hashable>(_ old: Element?, in elements: [Element], with new: Element) -> [Element] {
    guard let old, elements.contains(old) else { return CellRules.unique(elements + [new]) }
    return CellRules.unique(elements.map { $0 == old ? new : $0 })
  }
}
