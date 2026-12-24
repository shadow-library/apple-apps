import ShadowCore

/// What the ids in values are called, and where an option stands among its property's.
struct ValueNames: Sendable, Equatable {
  private let options: [OptionID: String]
  private let positions: [OptionID: Int]
  private let pages: [PageID: String]
  private let tags: [TagID: String]

  init(options: [OptionID: (name: String, position: Int)] = [:], pages: [PageID: String] = [:], tags: [TagID: String] = [:]) {
    self.options = options.mapValues(\.name)
    positions = options.mapValues(\.position)
    self.pages = pages
    self.tags = tags
  }

  func option(_ id: OptionID) -> String? { options[id] }
  func position(of option: OptionID) -> Int { positions[option] ?? .max }
  func page(_ id: PageID) -> String? { pages[id] }
  func tag(_ id: TagID) -> String? { tags[id] }

  /// The words a value holds, one for each option, page, tag, file or element. Numbers, dates and flags are written the same in every language.
  func words(of value: ComputedValue) -> [String] {
    switch value {
    case .empty, .error: []
    case .text(let text): [text]
    case .number(let number): [DecimalText.string(number)]
    case .flag(let flag): [flag ? "true" : "false"]
    case .date(let date): [date.text]
    case .options(let ids): ids.compactMap(option)
    case .pages(let ids): ids.compactMap(page)
    case .tags(let ids): ids.compactMap(tag)
    case .files(let files): files.map(\.name)
    case .list(let values): values.flatMap(words(of:))
    }
  }
}
