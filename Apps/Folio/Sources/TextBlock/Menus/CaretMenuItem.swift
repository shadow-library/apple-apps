import FolioCore
import Foundation

/// One line of a menu at the caret.
nonisolated struct CaretMenuItem: Hashable, Identifiable {
  enum Action: Hashable {
    case command(SlashCommand)
    case mention(InlineTarget, label: String)
    case pickDate
    case createPage(String)
  }

  let id: String
  let title: String
  var detail: String?
  let icon: MentionLook.Icon
  /// What is typed for the same thing.
  var hint: String?
  let action: Action
}

nonisolated struct CaretMenuSection: Hashable, Identifiable {
  let id: String
  var title: String?
  let items: [CaretMenuItem]
}

/// What the menus at the caret offer for what was typed so far.
enum CaretMenuItems {
  nonisolated static let pageLimit = 8

  /// Blocks in their groups while nothing was typed, then the best matches in one list.
  static func commands(_ query: String, isTemplate: Bool, locale: Locale = .current) -> [CaretMenuSection] {
    func name(_ command: SlashCommand) -> String? {
      SlashCommandLook(command.id).map { look in
        var name = look.name
        name.locale = locale
        return String(localized: name)
      }
    }
    let offered = SlashCommand.all.filter { command in SlashCommandLook(command.id) != nil && (isTemplate || command.action != .ask(.condition)) }
    let found = SlashCommand.matching(query, in: offered, name: name)
    func item(_ command: SlashCommand) -> CaretMenuItem? {
      guard let look = SlashCommandLook(command.id), let name = name(command) else { return nil }
      let detail = command.group == .turnInto && !query.isEmpty ? String(localized: "Turn Into", table: "TextBlock") : nil
      return CaretMenuItem(id: command.id, title: name, detail: detail, icon: .symbol(look.systemImage, nil), hint: look.hint, action: .command(command))
    }
    guard query.trimmingCharacters(in: .whitespaces).isEmpty else {
      let items = found.compactMap(item)
      return items.isEmpty ? [] : [CaretMenuSection(id: "found", items: items)]
    }
    return SlashCommand.Group.allCases.compactMap { group in
      let items = found.filter { $0.group == group }.compactMap(item)
      return items.isEmpty ? nil : CaretMenuSection(id: group.rawValue, title: String(localized: SlashCommandLook.title(of: group)), items: items)
    }
  }

  /// Dates and pages for `@`, only pages for `[[`. A new page comes last, for a name that no page has.
  static func mentions(_ query: String, pages: [QuickOpenMatch], today: CivilDate, offersDates: Bool, locale: Locale = .current) -> [CaretMenuSection] {
    let words = query.trimmingCharacters(in: .whitespaces)
    var sections = [CaretMenuSection]()
    let dates = offersDates ? dates(for: words, today: today, locale: locale) : []
    if !dates.isEmpty { sections.append(CaretMenuSection(id: "dates", title: String(localized: "Dates", table: "TextBlock"), items: dates)) }
    let found = pages.prefix(pageLimit).map { match in
      let title = PageNames.shown(match.page.title)
      return CaretMenuItem(
        id: "page.\(match.id.text)", title: title, detail: match.path.isEmpty ? nil : match.path.map { PageNames.shown($0.title) }.joined(separator: " / "),
        icon: MentionDirectory.icon(of: match.page) { _ in nil }, action: .mention(.page(match.id), label: title))
    }
    if !found.isEmpty { sections.append(CaretMenuSection(id: "pages", title: String(localized: "Pages", table: "TextBlock"), items: found)) }
    if !words.isEmpty, !pages.contains(where: { $0.page.title.compare(words, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
      let create = CaretMenuItem(
        id: "create", title: String(localized: "New Page “\(words)”", table: "TextBlock"), icon: .symbol("doc.badge.plus", nil), action: .createPage(words))
      sections.append(CaretMenuSection(id: "new", items: [create]))
    }
    return sections
  }

  private static func dates(for words: String, today: CivilDate, locale: Locale) -> [CaretMenuItem] {
    func item(_ id: String, _ value: DateValue, _ symbol: String = "calendar") -> CaretMenuItem {
      let full = DateText.string(value, locale: locale)
      let title = DateText.string(value, today: today, locale: locale)
      return CaretMenuItem(id: "date.\(id)", title: title, detail: title == full ? nil : full, icon: .symbol(symbol, nil), action: .mention(.date(value), label: full))
    }
    let pick = CaretMenuItem(id: "date.pick", title: String(localized: "Pick a Date…", table: "TextBlock"), icon: .symbol("calendar.badge.plus", nil), action: .pickDate)
    let near = [item("today", DateValue(today)), item("tomorrow", DateValue(today.adding(days: 1)))]
    guard !words.isEmpty else { return near + [pick] }
    if let read = DateWords(today: today, locale: locale).date(in: words) {
      return [near.first { $0.action == .mention(.date(read), label: DateText.string(read, locale: locale)) } ?? item("typed", read)]
    }
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .anchored]
    return near.enumerated().filter { index, item in
      item.title.range(of: words, options: options) != nil || (index == 0 ? "today" : "tomorrow").range(of: words, options: options) != nil
    }.map(\.element) + (["date", pick.title].contains { $0.range(of: words, options: options) != nil } ? [pick] : [])
  }
}

/// The line that Return would take. Nothing is chosen by itself when the only offer is a new page after an `@`, so that a sentence with an `@` in it stays one.
nonisolated struct CaretMenuHighlight: Equatable {
  private(set) var id: String?
  private var ids: [String] = []

  /// With `keeping`, what the owner moved to stays chosen as long as it is offered: more was found for the same words.
  mutating func offer(_ sections: [CaretMenuSection], choosesNewPage: Bool, keeping: Bool) {
    ids = sections.flatMap { $0.items.map(\.id) }
    if keeping, let id, ids.contains(id) { return }
    id = sections.flatMap(\.items).first { if case .createPage = $0.action { choosesNewPage } else { true } }?.id
  }

  mutating func move(by step: Int) {
    guard !ids.isEmpty else { return }
    let index = id.flatMap { ids.firstIndex(of: $0) }
    id = ids[index.map { ($0 + step + ids.count) % ids.count } ?? (step > 0 ? 0 : ids.count - 1)]
  }

  mutating func point(at new: String) { if ids.contains(new) { id = new } }
}
