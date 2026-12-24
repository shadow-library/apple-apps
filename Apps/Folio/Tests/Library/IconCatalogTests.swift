import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Library icon catalogs", TestTimeLimit.quick)
struct IconCatalogTests {
  @Test("should hold each emoji once, with words to find it by")
  func shouldHoldDistinctEmoji() {
    let emoji = EmojiCatalog.groups.flatMap(\.emoji)
    #expect(emoji.count > 400)
    #expect(Set(emoji.map(\.text)).count == emoji.count)
    #expect(emoji.allSatisfy { $0.text.count == 1 && EmojiCatalog.emoji(in: $0.text) == $0.text })
    #expect(emoji.allSatisfy { $0.words == $0.words.lowercased() && !$0.words.isEmpty })
  }

  @Test("should find an emoji in what was typed, but not in letters and digits")
  func shouldRecognizeEmoji() {
    #expect(EmojiCatalog.emoji(in: "a👍🏽b") == "👍🏽")
    #expect(EmojiCatalog.emoji(in: "🇵🇹") == "🇵🇹")
    #expect(EmojiCatalog.emoji(in: "🧑‍💻") == "🧑‍💻")
    #expect(EmojiCatalog.emoji(in: "❤️") == "❤️")
    #expect(EmojiCatalog.emoji(in: "Plan 3 #1 ©") == nil)
    #expect(EmojiCatalog.emoji(in: "") == nil)
  }

  @Test("should find by the beginnings of words, all of them")
  func shouldSearch() {
    #expect(EmojiCatalog.matching("sea wh").map(\.text) == ["🐳"])
    #expect(EmojiCatalog.matching("  ").isEmpty)
    #expect(SymbolCatalog.matching("calen").contains { $0.name == "calendar" })
    #expect(SymbolCatalog.matching("alendar").isEmpty == false, "a symbol is also found by its own name")
  }

  @Test("should hold each symbol once, in at least two hundred")
  func shouldHoldDistinctSymbols() {
    let symbols = SymbolCatalog.groups.flatMap(\.symbols)
    #expect(symbols.count >= 200)
    #expect(Set(symbols.map(\.name)).count == symbols.count)
    #expect(symbols.allSatisfy { !$0.label.isEmpty && $0.label != $0.name || $0.words.contains(" ") || $0.label == $0.name })
    #expect(SymbolCatalog.label(of: "doc.text") == "page")
    #expect(SymbolCatalog.label(of: "some.other") == "some other")
  }

  @Test("should keep the icons used last on this device, the newest first")
  func shouldKeepRecentIcons() throws {
    let defaults = try #require(UserDefaults(suiteName: "com.shadow.apps.folio.tests.\(UUID().uuidString)"))
    var recents = RecentIcons(in: defaults)
    #expect(recents.icons.isEmpty)
    recents.note(.emoji("🌱"), in: defaults)
    recents.note(.symbol("star", .blue), in: defaults)
    recents.note(.symbol("star", nil), in: defaults)
    recents.note(.emoji("🌱"), in: defaults)
    #expect(RecentIcons(in: defaults).icons == [.emoji("🌱"), .symbol("star", nil), .symbol("star", .blue)])
    for index in 0..<60 { recents.note(.symbol("circle.\(index)", nil), in: defaults) }
    #expect(RecentIcons(in: defaults).icons.count == 24)
    #expect(RecentIcons(in: defaults).icons.first == .symbol("circle.59", nil))
  }
}
