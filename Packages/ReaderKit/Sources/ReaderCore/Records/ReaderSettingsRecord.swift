import Foundation
import ShadowStore

public enum AppTheme: String, CaseIterable, Sendable {
  case system
  case light
  case dark
}

public enum ReaderTheme: String, CaseIterable, Sendable {
  case app
  case light
  case dark
  case paper
  case black
}

public enum ReadingMode: String, CaseIterable, Sendable {
  case continuous
  case paged
  case chapter
}

public enum ReaderFont: String, CaseIterable, Sendable {
  case serif
  case sans
  case rounded
  case mono
}

public enum TapZones: String, CaseIterable, Sendable {
  case standard
  case swapped
  case off
}

public struct ReaderSettingsRecord: KeyedReaderRecord {
  public static let kind = ReaderKind.settings

  public var appTheme: ReaderChoice<AppTheme>?
  public var readerTheme: ReaderChoice<ReaderTheme>?
  public var readingMode: ReaderChoice<ReadingMode>?
  public var font: ReaderChoice<ReaderFont>?
  public var textSize: Int?
  public var lineHeightPercent: Int?
  public var marginPoints: Int?
  public var paragraphSpacingPercent: Int?
  public var firstLineIndent: Bool?
  public var justified: Bool?
  public var hyphenated: Bool?
  public var tapZones: ReaderChoice<TapZones>?
  public var checksInBackground: Bool?
  public var checksOnWiFiOnly: Bool?
  public var notifiesNewChapters: Bool?
  public var downloadsAutomatically: Bool?
  public var automaticDownloadLimitBytes: Int?

  public init() {}

  public init(key: ReaderKey, reading reader: ReaderMemberReader<SettingsField>) throws(ReaderUnreadable) {
    guard case .settings = key else { throw .identity(key.ref) }
    appTheme = try reader.optional(.appTheme)
    readerTheme = try reader.optional(.readerTheme)
    readingMode = try reader.optional(.readingMode)
    font = try reader.optional(.font)
    textSize = try reader.optional(.textSize, within: Counts.positive)
    lineHeightPercent = try reader.optional(.lineHeightPercent, within: Counts.positive)
    marginPoints = try reader.optional(.marginPoints, within: Counts.natural)
    paragraphSpacingPercent = try reader.optional(.paragraphSpacingPercent, within: Counts.natural)
    firstLineIndent = try reader.optional(.firstLineIndent)
    justified = try reader.optional(.justified)
    hyphenated = try reader.optional(.hyphenated)
    tapZones = try reader.optional(.tapZones)
    checksInBackground = try reader.optional(.checksInBackground)
    checksOnWiFiOnly = try reader.optional(.checksOnWiFiOnly)
    notifiesNewChapters = try reader.optional(.notifiesNewChapters)
    downloadsAutomatically = try reader.optional(.downloadsAutomatically)
    automaticDownloadLimitBytes = try reader.optional(.automaticDownloadLimitBytes, within: Counts.natural)
  }

  public var key: ReaderKey { .settings }

  public var members: ReaderMembers<SettingsField> {
    var members = ReaderMembers<SettingsField>()
    members.put(.appTheme, appTheme)
    members.put(.readerTheme, readerTheme)
    members.put(.readingMode, readingMode)
    members.put(.font, font)
    members.put(.textSize, textSize)
    members.put(.lineHeightPercent, lineHeightPercent)
    members.put(.marginPoints, marginPoints)
    members.put(.paragraphSpacingPercent, paragraphSpacingPercent)
    members.put(.firstLineIndent, firstLineIndent)
    members.put(.justified, justified)
    members.put(.hyphenated, hyphenated)
    members.put(.tapZones, tapZones)
    members.put(.checksInBackground, checksInBackground)
    members.put(.checksOnWiFiOnly, checksOnWiFiOnly)
    members.put(.notifiesNewChapters, notifiesNewChapters)
    members.put(.downloadsAutomatically, downloadsAutomatically)
    members.put(.automaticDownloadLimitBytes, automaticDownloadLimitBytes)
    return members
  }

  public static func read<Source: ReaderRecordSource & ~Copyable>(in source: borrowing Source) throws(StoreError) -> ReaderReading<ReaderEntry<Self>> {
    try read(key: .settings, in: source)
  }

  @discardableResult
  public static func update(in transaction: inout WriteTransaction, _ change: (inout Self) throws(ReaderRecordError) -> Void) throws(ReaderRecordError) -> ChangeRecord? {
    let reading: ReaderReading<ReaderEntry<Self>>
    do throws(StoreError) {
      reading = try read(in: transaction)
    } catch {
      throw .store(error)
    }
    var settings: Self
    switch reading {
    case .absent: settings = Self()
    case .unreadable(let reason): throw .unreadable(Self().ref, reason)
    case .readable(let entry): settings = entry.record
    }
    try change(&settings)
    return try settings.save(in: &transaction)
  }
}
