import Foundation
import ReaderCore
import SwiftUI

enum LibraryText {
  static func gallery(_ group: GalleryGroup) -> Text {
    switch group {
    case .characters: Text("Characters", tableName: "Library")
    case .places: Text("Places", tableName: "Library")
    case .items: Text("Items", tableName: "Library")
    case .groups: Text("Groups", tableName: "Library")
    case .creatures: Text("Creatures", tableName: "Library")
    case .powers: Text("Powers", tableName: "Library")
    case .concepts: Text("Concepts", tableName: "Library")
    case .others: Text("Others", tableName: "Library")
    }
  }

  static func role(_ role: CharacterRole) -> Text {
    switch role {
    case .maleLead: Text("Male lead", tableName: "Library")
    case .femaleLead: Text("Female lead", tableName: "Library")
    case .side: Text("Side character", tableName: "Library")
    }
  }

  static func wiki(_ group: GalleryGroup) -> Text {
    group == .concepts ? Text("The World", tableName: "Library") : gallery(group)
  }

  static func filter(_ filter: LibraryFilter) -> Text {
    switch filter {
    case .reading: Text("Reading", tableName: "Library")
    case .planned: Text("Planned", tableName: "Library")
    case .finished: Text("Finished", tableName: "Library")
    case .all: Text("All", tableName: "Library")
    }
  }

  static func status(_ status: LibraryStatus) -> Text {
    switch status {
    case .reading: Text("Reading", tableName: "Library")
    case .planned: Text("Planned", tableName: "Library")
    case .finished: Text("Finished", tableName: "Library")
    case .onHold: Text("On Hold", tableName: "Library")
    case .dropped: Text("Dropped", tableName: "Library")
    }
  }

  static func publication(_ status: PublicationStatus) -> Text {
    switch status {
    case .ongoing: Text("Ongoing", tableName: "Library")
    case .completed: Text("Completed", tableName: "Library")
    case .hiatus: Text("Hiatus", tableName: "Library")
    }
  }

  static func sort(_ sort: LibrarySort) -> Text {
    switch sort {
    case .recent: Text("Recently Read", tableName: "Library")
    case .title: Text("Title", tableName: "Library")
    case .progress: Text("Progress", tableName: "Library")
    case .dateAdded: Text("Date Added", tableName: "Library")
    }
  }

  static func layout(_ layout: LibraryLayout) -> Text {
    switch layout {
    case .grid: Text("Covers", tableName: "Library")
    case .list: Text("List", tableName: "Library")
    }
  }

  static func layoutImage(_ layout: LibraryLayout) -> String {
    switch layout {
    case .grid: "square.grid.3x2"
    case .list: "list.bullet"
    }
  }

  static func place(of item: LibraryEntry) -> Text {
    guard let index = item.progress?.furthestChapterIndex else {
      return Text("\(item.work.chapterCount) chapters", tableName: "Library")
    }
    return Text("Ch. \(index + 1) of \(item.work.chapterCount)", tableName: "Library")
  }

  static func shortPlace(of item: LibraryEntry) -> Text {
    guard let index = item.progress?.furthestChapterIndex else { return place(of: item) }
    return Text("\(index + 1) of \(item.work.chapterCount)", tableName: "Library")
  }

  static func byline(of item: LibraryEntry) -> Text {
    let place = item.progress?.furthestChapterIndex.map { Text("Chapter \($0 + 1) of \(item.work.chapterCount)", tableName: "Library") } ?? place(of: item)
    guard let author = item.work.author else { return place }
    return Text("\(Text(verbatim: author)) · \(place)", tableName: "Library")
  }

  static func percent(_ fraction: Double) -> String {
    fraction.formatted(.percent.precision(.fractionLength(0)))
  }

  static func accessibilityLabel(of item: LibraryEntry, isLastRead: Bool) -> Text {
    var parts = [Text(verbatim: item.work.title)]
    if isLastRead { parts.append(Text("Last read", tableName: "Library")) }
    if let author = item.work.author { parts.append(Text("by \(author)", tableName: "Library")) }
    parts.append(place(of: item))
    if let fraction = item.bookFraction { parts.append(Text("\(percent(fraction)) read", tableName: "Library")) }
    if let count = item.newChapters, count > 0 { parts.append(Text("\(count) chapters ahead", tableName: "Library")) }
    if !item.isOnDevice { parts.append(Text("Not on this device", tableName: "Library")) }
    return parts.dropFirst().reduce(parts[0]) { Text("\($0), \($1)", tableName: "Library") }
  }
}
