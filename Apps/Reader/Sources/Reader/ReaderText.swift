import Foundation
import ReaderCore
import SwiftUI

enum ReaderText {
  static func chapterName(_ chapter: ReaderChapterInfo) -> String {
    let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
    let number = String(localized: "Chapter \(chapter.number)", table: "Reader")
    guard !title.isEmpty, title != number else { return number }
    return String(localized: "Chapter \(chapter.number): \(title)", table: "Reader")
  }

  static func percent(_ fraction: Double) -> String {
    fraction.formatted(.percent.precision(.fractionLength(0)))
  }

  static func place(_ chapter: ReaderChapterInfo, fraction: Double) -> String {
    String(localized: "Chapter \(chapter.number) · \(percent(fraction))", table: "Reader")
  }

  static func theme(_ theme: ReaderTheme) -> Text {
    switch theme {
    case .system: Text("Automatic", tableName: "Reader")
    case .light: Text("Light", tableName: "Reader")
    case .dark: Text("Dark", tableName: "Reader")
    case .paper: Text("Paper", tableName: "Reader")
    case .black: Text("Black", tableName: "Reader")
    }
  }

  static func typeface(_ typeface: ReaderTypeface) -> Text {
    switch typeface {
    case .serif: Text("Serif", tableName: "Reader")
    case .sans: Text("Sans Serif", tableName: "Reader")
    case .rounded: Text("Rounded", tableName: "Reader")
    case .mono: Text("Monospaced", tableName: "Reader")
    }
  }

  static func mode(_ mode: ReadingMode) -> Text {
    switch mode {
    case .scroll: Text("Scroll", tableName: "Reader")
    case .paged: Text("Pages", tableName: "Reader")
    case .chapter: Text("By Chapter", tableName: "Reader")
    }
  }

  static func alignment(_ alignment: ReaderAlignment) -> Text {
    switch alignment {
    case .natural: Text("Ragged", tableName: "Reader")
    case .justified: Text("Justified", tableName: "Reader")
    }
  }

  static func tapZones(_ layout: TapZoneLayout) -> Text {
    switch layout {
    case .standard: Text("Forward on the Right", tableName: "Reader")
    case .swapped: Text("Forward on the Left", tableName: "Reader")
    case .off: Text("Off", tableName: "Reader")
    }
  }

  static func preset(_ preset: AppearancePreset) -> Text {
    switch preset {
    case .compact: Text("Compact", tableName: "Reader")
    case .comfortable: Text("Comfortable", tableName: "Reader")
    case .largePrint: Text("Large Print", tableName: "Reader")
    }
  }

  static func scope(_ scope: AppearanceScope) -> Text {
    switch scope {
    case .everyNovel: Text("Every Novel", tableName: "Reader")
    case .thisNovel: Text("This Novel", tableName: "Reader")
    }
  }
}
