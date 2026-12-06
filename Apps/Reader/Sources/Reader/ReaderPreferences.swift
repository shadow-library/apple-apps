import Foundation
import ReaderCore

nonisolated enum AppearanceScope: String, CaseIterable, Identifiable, Sendable {
  case everyNovel
  case thisNovel

  var id: Self { self }
}

struct ReaderPreferences {
  static let appearanceKey = "com.shadow.apps.reader.reader.appearance"
  static let novelAppearancesKey = "com.shadow.apps.reader.reader.novel-appearances"
  static let tapZoneHintKey = "com.shadow.apps.reader.reader.tap-zone-hint-shown"
  static let asksAboutOtherDevicesKey = "com.shadow.apps.reader.reader.asks-about-other-devices"

  let defaults: UserDefaults

  var appearance: ReadingAppearance {
    get { decode(ReadingAppearance.self, forKey: Self.appearanceKey) ?? .standard }
    nonmutating set { encode(newValue.clamped(), forKey: Self.appearanceKey) }
  }

  var hasShownTapZoneHint: Bool {
    get { defaults.bool(forKey: Self.tapZoneHintKey) }
    nonmutating set { defaults.set(newValue, forKey: Self.tapZoneHintKey) }
  }

  var asksAboutOtherDevices: Bool {
    get { defaults.object(forKey: Self.asksAboutOtherDevicesKey) as? Bool ?? true }
    nonmutating set { defaults.set(newValue, forKey: Self.asksAboutOtherDevicesKey) }
  }

  func override(for novel: NovelID) -> ReadingAppearance? {
    overrides[novel.text]
  }

  func appearance(for novel: NovelID) -> ReadingAppearance {
    override(for: novel) ?? appearance
  }

  func scope(for novel: NovelID) -> AppearanceScope {
    override(for: novel) == nil ? .everyNovel : .thisNovel
  }

  func save(_ appearance: ReadingAppearance, for novel: NovelID, scope: AppearanceScope) {
    var overrides = overrides
    switch scope {
    case .everyNovel:
      self.appearance = appearance
      overrides[novel.text] = nil
    case .thisNovel:
      overrides[novel.text] = appearance.clamped()
    }
    encode(overrides, forKey: Self.novelAppearancesKey)
  }

  func forget(_ novel: NovelID) {
    var overrides = overrides
    guard overrides.removeValue(forKey: novel.text) != nil else { return }
    encode(overrides, forKey: Self.novelAppearancesKey)
  }

  private var overrides: [String: ReadingAppearance] {
    decode([String: ReadingAppearance].self, forKey: Self.novelAppearancesKey) ?? [:]
  }

  private func decode<Value: Decodable>(_ type: Value.Type, forKey key: String) -> Value? {
    guard let data = defaults.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }

  private func encode(_ value: some Encodable, forKey key: String) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    defaults.set(data, forKey: key)
  }
}
