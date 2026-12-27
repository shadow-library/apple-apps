import FolioCore
import SwiftUI

/// What the Format, Edit and Insert menus ask of the editor that has the caret.
nonisolated enum EditorCommand: Hashable, CaseIterable {
  case bold, italic, underline, strikethrough, code, highlight, link, clearFormatting
  case text, heading1, heading2, heading3, bulletedList, numberedList, todo, toggle, quote, callout, codeBlock
  case indent, outdent, moveUp, moveDown, duplicate, toggleCheck
  case insertImage, insertFile, insertTable, insertDivider, insertPage, insertDatabase, insertDate, insertTemplate
}

/// Published by the page that is being edited; the menus are disabled without one.
struct EditorCommandTarget {
  let isActive: (EditorCommand) -> Bool
  let canPerform: (EditorCommand) -> Bool
  let perform: (EditorCommand) -> Void
}

/// Published by the page on screen, whether or not its text has the caret.
struct PageCommandTarget {
  let page: PageID
  let find: () -> Void
  let findNext: () -> Void
  let findPrevious: () -> Void
}

extension FocusedValues {
  @Entry var folioWindow: FolioWindowModel?
  @Entry var folioEditor: EditorCommandTarget?
  @Entry var folioPage: PageCommandTarget?
}

struct FolioCommands: Commands {
  let holder: FolioServicesHolder
  @FocusedValue(\.folioWindow) private var window
  @FocusedValue(\.folioEditor) private var editor
  @FocusedValue(\.folioPage) private var page

  private var navigator: FolioNavigator? { window?.navigator }

  var body: some Commands {
    CommandGroup(replacing: .newItem) {
      Button {
        navigator?.sheet = .newPage(.workspace)
      } label: {
        Text("New Page", tableName: "App")
      }
      .keyboardShortcut("n")
      .disabled(navigator == nil)
      Button {
        if let window, let services = holder.services { PageActions(services: services, window: window).quickNote() }
      } label: {
        Text("Quick Note", tableName: "App")
      }
      .keyboardShortcut("n", modifiers: [.command, .control])
      .disabled(navigator == nil)
      Button {
        navigator?.sheet = .templatePicker(.newPage(.workspace))
      } label: {
        Text("New from Template…", tableName: "App")
      }
      .keyboardShortcut("n", modifiers: [.command, .option])
      .disabled(navigator == nil)
      WindowCommands(navigator: navigator)
      Divider()
      Button {
        navigator?.isPaletteShown = true
      } label: {
        Text("Open Quickly…", tableName: "App")
      }
      .keyboardShortcut("o")
      .disabled(navigator == nil)
    }
    CommandGroup(replacing: .importExport) {
      Button {
        navigator?.sheet = .importFiles([])
      } label: {
        Text("Import…", tableName: "App")
      }
      .keyboardShortcut("i", modifiers: [.command, .shift])
      .disabled(navigator == nil)
      Button {
        if let page = navigator?.page { navigator?.sheet = .export(.pages([page])) }
      } label: {
        Text("Export Page…", tableName: "App")
      }
      .keyboardShortcut("e", modifiers: [.command, .shift])
      .disabled(navigator?.page == nil)
      Button {
        navigator?.sheet = .export(.workspace)
      } label: {
        Text("Export Workspace…", tableName: "App")
      }
      .disabled(navigator == nil)
    }
    CommandGroup(replacing: .printItem) {
      Button {
        if let page = navigator?.page { navigator?.sheet = .export(.print(page)) }
      } label: {
        Text("Print…", tableName: "App")
      }
      .keyboardShortcut("p")
      .disabled(navigator?.page == nil)
    }
    CommandGroup(after: .textEditing) {
      Button {
        page?.find()
      } label: {
        Text("Find in Page…", tableName: "App")
      }
      .keyboardShortcut("f")
      .disabled(page == nil)
      Button {
        page?.findNext()
      } label: {
        Text("Find Next", tableName: "App")
      }
      .keyboardShortcut("g")
      .disabled(page == nil)
      Button {
        page?.findPrevious()
      } label: {
        Text("Find Previous", tableName: "App")
      }
      .keyboardShortcut("g", modifiers: [.command, .shift])
      .disabled(page == nil)
      Button {
        navigator?.open(.search)
      } label: {
        Text("Search Workspace", tableName: "App")
      }
      .keyboardShortcut("f", modifiers: [.command, .shift])
      .disabled(navigator == nil)
    }
    FormatCommands(editor: editor)
    #if os(macOS)
      SidebarCommands()
    #endif
    GoCommands(navigator: navigator)
    CommandGroup(replacing: .help) {}
  }
}

/// What opens another window, which an iPhone has none of.
private struct WindowCommands: View {
  let navigator: FolioNavigator?
  @Environment(\.openWindow) private var openWindow
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

  var body: some View {
    if supportsMultipleWindows {
      Button {
        openWindow(id: FolioApp.mainWindow)
      } label: {
        Text("New Window", tableName: "App")
      }
      .keyboardShortcut("n", modifiers: [.command, .shift])
      Button {
        if let place = navigator?.place { openWindow(id: FolioApp.pageWindow, value: place) }
      } label: {
        Text("Open Page in New Window", tableName: "App")
      }
      .disabled(navigator?.page == nil)
    }
  }
}

private struct GoCommands: Commands {
  let navigator: FolioNavigator?

  var body: some Commands {
    CommandMenu(Text("Go", tableName: "App")) {
      Button {
        navigator?.goBack()
      } label: {
        Text("Back", tableName: "App")
      }
      .keyboardShortcut("[")
      .disabled(navigator?.canGoBack != true)
      Button {
        navigator?.goForward()
      } label: {
        Text("Forward", tableName: "App")
      }
      .keyboardShortcut("]")
      .disabled(navigator?.canGoForward != true)
      Divider()
      ForEach(Array(FolioCommandPlace.allCases.enumerated()), id: \.element) { index, entry in
        Button {
          navigator?.open(entry.place)
        } label: {
          Text(entry.title)
        }
        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
        .disabled(navigator == nil)
      }
    }
  }
}

nonisolated enum FolioCommandPlace: CaseIterable {
  case home, search, templates, trash

  var place: FolioPlace {
    switch self {
    case .home: .home
    case .search: .search
    case .templates: .templates
    case .trash: .trash
    }
  }

  var title: LocalizedStringResource {
    switch self {
    case .home: LocalizedStringResource("Home", table: "App")
    case .search: LocalizedStringResource("Search", table: "App")
    case .templates: LocalizedStringResource("Templates", table: "App")
    case .trash: LocalizedStringResource("Trash", table: "App")
    }
  }
}

private struct FormatCommands: Commands {
  let editor: EditorCommandTarget?

  var body: some Commands {
    // The system has a Format menu for this group, so a menu of our own would stand beside it.
    CommandGroup(replacing: .textFormatting) {
      item(.bold, Text("Bold", tableName: "App"), "b")
      item(.italic, Text("Italic", tableName: "App"), "i")
      item(.underline, Text("Underline", tableName: "App"), "u")
      item(.strikethrough, Text("Strikethrough", tableName: "App"), "x", [.command, .shift])
      item(.code, Text("Inline Code", tableName: "App"), "e")
      item(.highlight, Text("Highlight", tableName: "App"), "h", [.command, .shift])
      item(.link, Text("Add Link…", tableName: "App"), "k")
      item(.clearFormatting, Text("Clear Formatting", tableName: "App"), "\\")
      Divider()
      Menu {
        item(.text, Text("Text", tableName: "App"), "0", [.command, .option])
        item(.heading1, Text("Heading 1", tableName: "App"), "1", [.command, .option])
        item(.heading2, Text("Heading 2", tableName: "App"), "2", [.command, .option])
        item(.heading3, Text("Heading 3", tableName: "App"), "3", [.command, .option])
        item(.todo, Text("To-Do", tableName: "App"), "4", [.command, .option])
        item(.bulletedList, Text("Bulleted List", tableName: "App"), "5", [.command, .option])
        item(.numberedList, Text("Numbered List", tableName: "App"), "6", [.command, .option])
        item(.toggle, Text("Toggle", tableName: "App"), "7", [.command, .option])
        item(.codeBlock, Text("Code Block", tableName: "App"), "8", [.command, .option])
        item(.quote, Text("Quote", tableName: "App"), "9", [.command, .option])
        item(.callout, Text("Callout", tableName: "App"))
      } label: {
        Text("Turn Into", tableName: "App")
      }
      Divider()
      item(.indent, Text("Indent", tableName: "App"))
      item(.outdent, Text("Outdent", tableName: "App"))
      item(.moveUp, Text("Move Up", tableName: "App"), .upArrow, [.command, .shift])
      item(.moveDown, Text("Move Down", tableName: "App"), .downArrow, [.command, .shift])
      item(.duplicate, Text("Duplicate", tableName: "App"), "d")
      item(.toggleCheck, Text("Check or Uncheck", tableName: "App"), .return)
    }
    CommandMenu(Text("Insert", tableName: "App")) {
      item(.insertImage, Text("Image…", tableName: "App"))
      item(.insertFile, Text("File…", tableName: "App"))
      item(.insertTable, Text("Table", tableName: "App"))
      item(.insertDivider, Text("Divider", tableName: "App"))
      item(.insertDate, Text("Date", tableName: "App"))
      Divider()
      item(.insertPage, Text("Subpage", tableName: "App"))
      item(.insertDatabase, Text("Database", tableName: "App"))
      item(.insertTemplate, Text("From Template…", tableName: "App"))
    }
  }

  @ViewBuilder
  private func item(_ command: EditorCommand, _ title: Text, _ key: KeyEquivalent? = nil, _ modifiers: EventModifiers = .command) -> some View {
    let button = Toggle(isOn: Binding(get: { editor?.isActive(command) == true }, set: { _ in editor?.perform(command) })) { title }
      .disabled(editor?.canPerform(command) != true)
    if let key {
      button.keyboardShortcut(key, modifiers: modifiers)
    } else {
      button
    }
  }
}
