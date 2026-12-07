import ReaderCore
import SwiftUI

/// The menu bar's commands, read from the focused window's navigator and open reader, and disabled without one. Command-N stays New Window; Command-O
/// imports a novel.
struct ReaderCommands: Commands {
  @FocusedValue(\.readerNavigator) private var navigator
  @FocusedValue(\.readerModel) private var reader

  var body: some Commands {
    CommandGroup(after: .newItem) {
      Button {
        navigator?.importNovel()
      } label: {
        Text("Import Novel…", tableName: "App")
      }
      .keyboardShortcut("o")
      .disabled(navigator == nil)
    }
    CommandGroup(replacing: .appSettings) {
      Button {
        navigator?.show(.settings)
      } label: {
        Text("Settings…", tableName: "App")
      }
      .keyboardShortcut(",")
      .disabled(navigator == nil)
    }
    CommandMenu(Text("Go", tableName: "App")) {
      ForEach(Array(ReaderSection.allCases.enumerated()), id: \.element) { index, section in
        Button {
          navigator?.show(section)
        } label: {
          Text(section.title)
        }
        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
        .disabled(navigator == nil)
      }
    }
    CommandMenu(Text("Reading", tableName: "App")) {
      ReaderMenu(reader: reader)
    }
  }
}

private struct ReaderMenu: View {
  let reader: ReaderModel?

  var body: some View {
    sheetButton(.contents, title: Text("Contents", tableName: "App")).keyboardShortcut("c", modifiers: [.command, .option])
    sheetButton(.bookmarks, title: Text("Bookmarks", tableName: "App")).keyboardShortcut("b", modifiers: [.command, .option])
    sheetButton(.appearance, title: Text("Appearance", tableName: "App"))
    Picker(selection: Binding(get: { reader?.appearance.mode ?? .scroll }, set: { reader?.setMode($0) })) {
      ForEach(ReadingMode.allCases) { mode in
        ReaderText.mode(mode).tag(mode)
      }
    } label: {
      Text("Mode", tableName: "App")
    }
    .disabled(ready == nil)
    Divider()
    Button {
      guard let ready else { return }
      Task { await ready.goToPreviousChapter(intent: .chosen) }
    } label: {
      Text("Go to Previous Chapter", tableName: "App")
    }
    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
    .disabled(ready?.previousChapter == nil)
    Button {
      guard let ready else { return }
      Task { await ready.goToNextChapter(intent: .chosen) }
    } label: {
      Text("Go to Next Chapter", tableName: "App")
    }
    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
    .disabled(ready?.nextChapter == nil)
  }

  /// The open reader once its novel has loaded and no sheet covers it.
  private var ready: ReaderModel? {
    guard let reader, reader.phase == .ready, reader.chrome.sheet == nil else { return nil }
    return reader
  }

  private func sheetButton(_ sheet: ReaderSheet, title: Text) -> some View {
    Button {
      ready?.chrome.present(sheet)
    } label: {
      title
    }
    .disabled(ready == nil)
  }
}
