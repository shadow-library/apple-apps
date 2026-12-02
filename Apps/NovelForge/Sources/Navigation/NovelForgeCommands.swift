import SwiftUI

extension FocusedValues {
  @Entry var newNovel: (() -> Void)?
  @Entry var novelNavigator: NovelNavigator?
}

struct NovelForgeCommands: Commands {
  @FocusedValue(\.newNovel) private var newNovel
  @FocusedValue(\.novelNavigator) private var navigator
  @Environment(\.openWindow) private var openWindow

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button {
        newNovel?()
      } label: {
        Text("New Novel", tableName: "Library")
      }
      .keyboardShortcut("n")
      .disabled(newNovel == nil)
      Button {
        openWindow(id: NovelForgeApp.libraryWindow)
      } label: {
        Text("New Window", tableName: "Navigation")
      }
      .keyboardShortcut("n", modifiers: [.command, .shift])
    }
    #if os(macOS)
      SidebarCommands()
    #endif
    CommandGroup(after: .sidebar) {
      Divider()
      ForEach(Array(NovelSection.allCases.enumerated()), id: \.element) { index, section in
        Button {
          navigator?.show(section)
        } label: {
          Text(section.title)
        }
        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
        .disabled(navigator == nil)
      }
    }
    CommandGroup(replacing: .help) {}
  }
}
