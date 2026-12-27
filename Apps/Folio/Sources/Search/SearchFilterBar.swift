import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The choices beside the words, in one line that scrolls sideways when it does not fit.
struct SearchFilterBar: View {
  @Binding var choices: SearchChoices
  let chosenTags: [TagRecord]
  var onScopeClosed: () -> Void = {}
  @State private var recent: [PageSummary] = []
  @State private var isChoosingPage = false
  @State private var isChoosingTags = false
  @Environment(FolioServices.self) private var services

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: Spacing.space2) {
        scope
        kinds
        tags
        age
        FilterToggle(title: Text("Titles Only", tableName: "Search"), identifier: SearchAccessibilityID.titlesOnly, isOn: $choices.titlesOnly)
        moreFilters
        if choices.hasFilters {
          Button {
            choices.clearFilters()
          } label: {
            Text("Clear Filters", tableName: "Search")
          }
          .buttonStyle(.shadowPlain)
          .controlSize(.small)
          .accessibilityIdentifier(SearchAccessibilityID.clearFilters)
        }
      }
      .padding(.horizontal, Spacing.space4)
    }
    .scrollIndicators(.hidden)
    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    .task { await loadRecent() }
    .sheet(isPresented: $isChoosingPage, onDismiss: onScopeClosed) {
      SearchScopeSheet { choices.inside = $0 }
    }
  }

  private var scope: some View {
    Menu {
      Group {
        ShadowMenuChoice(isSelected: choices.inside == nil, identifier: SearchAccessibilityID.scopeWorkspace) {
          choices.inside = nil
        } title: {
          Text("Whole Workspace", tableName: "Search")
        }
        if !offered.isEmpty {
          Section {
            ForEach(offered) { page in
              ShadowMenuChoice(isSelected: choices.inside?.id == page.id, identifier: SearchAccessibilityID.scope(page.id)) {
                choices.inside = page
              } title: {
                Text(verbatim: SearchWords.title(of: page))
              }
            }
          } header: {
            Text("Inside a page", tableName: "Search")
          }
        }
        Section {
          Button {
            isChoosingPage = true
          } label: {
            Text("Choose a Page…", tableName: "Search")
          }
          .accessibilityIdentifier(SearchAccessibilityID.scopeChoose)
        }
      }
      .shadowMenuContent()
    } label: {
      FilterChip(
        title: choices.inside.map { Text(verbatim: SearchWords.title(of: $0)) } ?? Text("Whole Workspace", tableName: "Search"), systemImage: "scope",
        isActive: choices.inside != nil
      )
    }
    .filterMenu()
    .accessibilityLabel(Text("Search in", tableName: "Search"))
    .accessibilityValue(choices.inside.map { Text(verbatim: SearchWords.title(of: $0)) } ?? Text("Whole Workspace", tableName: "Search"))
    .accessibilityIdentifier(SearchAccessibilityID.scope)
  }

  /// The page searched in stays among those offered, though it was opened long ago.
  private var offered: [PageSummary] {
    guard let inside = choices.inside, !recent.contains(where: { $0.id == inside.id }) else { return recent }
    return [inside] + recent
  }

  private var kinds: some View {
    Menu {
      Group {
        ShadowMenuChoice(isSelected: choices.types.isEmpty, identifier: SearchAccessibilityID.kindAny) {
          choices.types = []
        } title: {
          Text("Any Kind", tableName: "Search")
        }
        Divider()
        ForEach(SearchType.allCases, id: \.self) { type in
          ShadowMenuChoice(isSelected: choices.types.contains(type), identifier: SearchAccessibilityID.kind(type.rawValue)) {
            choices.toggle(type)
          } title: {
            Text(type.plural)
          }
        }
      }
      .shadowMenuContent()
    } label: {
      FilterChip(title: kindsTitle, isActive: !choices.types.isEmpty)
    }
    .filterMenu()
    .staysOpenOnTouch()
    .accessibilityLabel(Text("Kind", tableName: "Search"))
    .accessibilityValue(kindsTitle)
    .accessibilityIdentifier(SearchAccessibilityID.kind)
  }

  private var kindsTitle: Text {
    guard let type = choices.types.first else { return Text("Any Kind", tableName: "Search") }
    return choices.types.count == 1 ? Text(type.plural) : Text("\(choices.types.count) Kinds", tableName: "Search")
  }

  private var tags: some View {
    Button {
      isChoosingTags = true
    } label: {
      FilterChip(title: tagsTitle, isActive: !chosenTags.isEmpty)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Tags", tableName: "Search"))
    .accessibilityValue(tagsTitle)
    .accessibilityIdentifier(SearchAccessibilityID.tags)
    .modifier(TagFilterPresentation(isPresented: $isChoosingTags, choices: $choices))
  }

  private var tagsTitle: Text {
    guard let tag = chosenTags.first else { return Text("Any Tag", tableName: "Search") }
    return chosenTags.count == 1 ? Text(verbatim: tag.name) : Text("\(chosenTags.count) Tags", tableName: "Search")
  }

  private var age: some View {
    Menu {
      ForEach(SearchChoices.Age.allCases) { age in
        ShadowMenuChoice(isSelected: choices.age == age, identifier: SearchAccessibilityID.age(age.rawValue)) {
          choices.age = age
        } title: {
          Text(age.title)
        }
      }
      .shadowMenuContent()
    } label: {
      FilterChip(title: Text(choices.age.title), isActive: choices.age != .any)
    }
    .filterMenu()
    .accessibilityLabel(Text("Edited", tableName: "Search"))
    .accessibilityValue(Text(choices.age.title))
    .accessibilityIdentifier(SearchAccessibilityID.age)
  }

  private var moreFilters: some View {
    let isActive = choices.favoritesOnly || choices.includesTrash || choices.includesTemplates
    return Menu {
      Group {
        ShadowMenuChoice(isSelected: choices.favoritesOnly, identifier: SearchAccessibilityID.favorites) {
          choices.favoritesOnly.toggle()
        } title: {
          Text("Favorites Only", tableName: "Search")
        }
        Divider()
        ShadowMenuChoice(isSelected: choices.includesTrash, identifier: SearchAccessibilityID.trash) {
          choices.includesTrash.toggle()
        } title: {
          Text("Include Trash", tableName: "Search")
        }
        ShadowMenuChoice(isSelected: choices.includesTemplates, identifier: SearchAccessibilityID.templates) {
          choices.includesTemplates.toggle()
        } title: {
          Text("Include Templates", tableName: "Search")
        }
      }
      .shadowMenuContent()
    } label: {
      FilterChip(title: Text("More", tableName: "Search"), isActive: isActive)
    }
    .filterMenu()
    .staysOpenOnTouch()
    .accessibilityLabel(Text("More filters", tableName: "Search"))
    .accessibilityAddTraits(isActive ? .isSelected : [])
    .accessibilityIdentifier(SearchAccessibilityID.moreFilters)
  }

  private func loadRecent() async {
    let pages = try? await services.workspace.read { reads in try RecentPages.opened(limit: 6, in: reads) }
    if let pages { recent = pages.map(\.page) }
  }
}

/// The tags to choose from: beside the filter where there is room, and as a sheet on a phone.
private struct TagFilterPresentation: ViewModifier {
  @Binding var isPresented: Bool
  @Binding var choices: SearchChoices
  @Environment(FolioNavigator.self) private var navigator

  func body(content: Content) -> some View {
    if navigator.layout == .tabs {
      content.sheet(isPresented: $isPresented) {
        TagFilterList(choices: $choices)
          .shadowSheetHeader(
            Text("Tags", tableName: "Search"), contentInsets: .none,
            cancel: ShadowSheetCancel(Text("Done", tableName: "Search"), systemImage: "checkmark", identifier: SearchAccessibilityID.tagDone) { isPresented = false }
          )
          .shadowSheetStyle(.partial)
      }
    } else {
      content.popover(isPresented: $isPresented, arrowEdge: .bottom) {
        TagFilterList(choices: $choices, fitsList: true).frame(width: 280)
      }
    }
  }
}

struct TagFilterList: View {
  @Binding var choices: SearchChoices
  /// As high as all the tags need, up to a limit, and the same while some are searched for.
  var fitsList = false
  @State private var text = ""
  @State private var tags = ReadObserver<TagList>()
  @State private var attempt = 0
  @Environment(FolioServices.self) private var services

  var body: some View {
    VStack(spacing: 0) {
      TextField(Text("Find a tag", tableName: "Search"), text: $text)
        .autocorrectionDisabled()
        .shadowField(identifier: SearchAccessibilityID.tagField) {
          Image(systemName: "magnifyingglass").accessibilityHidden(true)
        } trailing: {
          if !text.isEmpty {
            IconButton(title: Text("Clear Search", tableName: "Search"), systemImage: "xmark.circle.fill", identifier: SearchAccessibilityID.tagClear) { text = "" }
          }
        }
        .padding(Spacing.space3)
      content
    }
    .task(id: attempt) { await tags.run { services.workspace.observe(TagList.kinds) { reads in try TagList.load(locale: .current, in: reads) } } }
  }

  @ViewBuilder
  private var content: some View {
    switch tags.state {
    case .loading: ShadowLoading(Text("Loading tags", tableName: "Search"))
    case .failed(let error):
      ShadowContentUnavailable(Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }) {
        Button {
          attempt += 1
        } label: {
          Text("Try Again", tableName: "Search")
        }
        .accessibilityIdentifier(SearchAccessibilityID.tagTryAgain)
      }
    case .loaded(let list):
      let found = list.matching(text)
      Group {
        if found.isEmpty {
          ShadowContentUnavailable(text.isEmpty ? Text("No tags yet", tableName: "Search") : Text("No tag matches", tableName: "Search"), systemImage: "tag") { EmptyView() }
        } else {
          ScrollView {
            LazyVStack(spacing: 0) { ForEach(found) { row($0) } }.padding(.horizontal, Spacing.space2).padding(.bottom, Spacing.space2)
          }
        }
      }
      .frame(height: fitsList ? min(max(CGFloat(list.matching("").count) * ShadowMetrics.rowHeight + Spacing.space2, Self.leastHeight), Self.mostHeight) : nil)
    }
  }

  /// Room for the words that say no tag matches.
  private static let leastHeight: CGFloat = 128
  private static let mostHeight: CGFloat = 280

  private func row(_ tag: TagRecord) -> some View {
    let isOn = choices.tags.contains(tag.id)
    return Button {
      choices.toggle(tag: tag.id)
    } label: {
      HStack(spacing: Spacing.space2) {
        ColorChip(title: tag.name, color: tag.color)
        Spacer(minLength: Spacing.space2)
        if isOn { Image(systemName: "checkmark").foregroundStyle(ShadowColor.accentText).accessibilityHidden(true) }
      }
      .padding(.horizontal, Spacing.space2)
      .frame(minHeight: ShadowMetrics.rowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.shadowRow)
    .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
    .accessibilityIdentifier(SearchAccessibilityID.tag(tag.id))
  }
}

/// Chooses a page to search inside of.
private struct SearchScopeSheet: View {
  let choose: (PageSummary) -> Void
  @State private var selection = PageContainer.workspace
  /// False while the page chosen before is not in the list that what is typed asks for.
  @State private var isSettled = true
  @State private var isWorking = false
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    PagePicker(selection: $selection, isSettled: $isSettled, onReturn: confirm)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .shadowSheetHeader(
        Text("Search Inside a Page", tableName: "Search"), contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Search"), identifier: SearchAccessibilityID.scopeCancel) { dismiss() },
        confirm: ShadowSheetConfirm(
          Text("Choose", tableName: "Search"), isDisabled: selection.parent == nil || !isSettled || isWorking, submitShortcut: true, identifier: SearchAccessibilityID.scopeConfirm
        ) { confirm() }
      )
      .shadowSheetStyle(.form)
      #if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 440, idealHeight: 520)
      #endif
  }

  private func confirm() {
    guard let id = selection.parent, isSettled, !isWorking else { return }
    isWorking = true
    window.perform {
      defer { dismiss() }
      if let page = try await services.workspace.read({ reads in try reads.page(id) }) { choose(PageSummary(page)) }
    }
  }
}
