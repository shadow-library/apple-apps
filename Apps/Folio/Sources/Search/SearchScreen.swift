import Accessibility
import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Finds words anywhere in the workspace. The field and the choices stay at the top; below them are the results by page, or what was looked for lately.
struct SearchScreen: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    SearchContent(model: window.search, defaults: services.defaults, day: services.day)
  }
}

private struct SearchContent: View {
  private struct Attempt: Equatable {
    var request: SearchModel.Request
    var count: Int
  }

  @Bindable var model: SearchModel
  let day: DayClock
  @State private var recents: RecentSearches
  @State private var attempts = 0
  @FocusState private var isFieldFocused: Bool
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(FolioNavigator.self) private var navigator
  @Environment(\.openWindow) private var openWindow
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning

  init(model: SearchModel, defaults: UserDefaults, day: DayClock) {
    self.model = model
    self.day = day
    _recents = State(initialValue: RecentSearches(defaults: defaults))
  }

  private var request: SearchModel.Request { SearchModel.Request(text: model.text, choices: model.choices, tags: chosenTags.map(\.name), today: day.today) }
  private var chosenTags: [TagRecord] { model.choices.chosenTags(in: services.library.tags) }

  var body: some View {
    ScrollViewReader { proxy in
      content
        .safeAreaBar(edge: .top, spacing: 0) { header }
        .onChange(of: model.selection) { _, selection in if let selection { proxy.scrollTo(selection) } }
    }
    .scrollDismissesKeyboard(.immediately)
    .navigationTitle(Text("Search", tableName: "Search"))
    .shadowScreen(.pushed)
    .task(id: Attempt(request: request, count: attempts)) { await model.answer(request, in: services.workspace) }
    .task(id: model.hits.map(\.id)) { await model.followHits(in: services.workspace) { attempts += 1 } }
    .onAppear { recents.refresh() }
    .onChange(of: services.library.tags, initial: true) { _, tags in if let tags { model.choices.forgetTags(missingFrom: tags) } }
    .onChange(of: navigator.searchRequests, initial: true) { _, requests in takeCaret(requests) }
    .onChange(of: model.isWorking) { _, isWorking in if !isWorking { announce() } }
  }

  private var header: some View {
    VStack(spacing: Spacing.space2) {
      field.padding(.horizontal, Spacing.space4).background { newWindowShortcut }
      SearchFilterBar(choices: $model.choices, chosenTags: chosenTags) { isFieldFocused = true }
    }
    .padding(.vertical, Spacing.space2)
    .frame(maxWidth: SearchLayout.width)
    .frame(maxWidth: .infinity)
  }

  /// Command-Return for the result the arrow keys stand on. A button takes it before the menu bar does.
  private var newWindowShortcut: some View {
    Button {
      if let target = model.target { open(target, inNewWindow: true) }
    } label: {
      Text("Open in New Window", tableName: "Search")
    }
    .keyboardShortcut(.return, modifiers: .command)
    .disabled(!isFieldFocused || model.selection == nil)
    .focusable(false)
    .opacity(0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .accessibilityIdentifier(SearchAccessibilityID.newWindow)
  }

  private var field: some View {
    TextField(Text("Search titles, text and values", tableName: "Search"), text: $model.text)
      .focused($isFieldFocused)
      .autocorrectionDisabled()
      #if os(iOS)
        .textInputAutocapitalization(.never)
      #endif
      .submitLabel(.search)
      .onSubmit(submit)
      .onKeyPress(.downArrow) { move(1) }
      .onKeyPress(.upArrow) { move(-1) }
      #if os(macOS)
        .onExitCommand(perform: leaveField)
      #else
        .onKeyPress(.escape) {
          leaveField()
          return .handled
        }
      #endif
      .shadowField(isFocused: isFieldFocused, identifier: SearchAccessibilityID.field) {
        Image(systemName: "magnifyingglass").accessibilityHidden(true)
      } trailing: {
        HStack(spacing: Spacing.space1) {
          if model.isWorking { ProgressView().controlSize(.small).accessibilityLabel(Text("Searching", tableName: "Search")) }
          if !model.text.isEmpty {
            IconButton(title: Text("Clear Search", tableName: "Search"), systemImage: "xmark.circle.fill", identifier: SearchAccessibilityID.clearText) {
              model.text = ""
              isFieldFocused = true
            }
          }
        }
      }
  }

  @ViewBuilder
  private var content: some View {
    switch model.outcome {
    case .idle:
      SearchIdleView(recents: recents) { text in
        model.text = text
        recents.remember(text)
      } insert: { tip in
        model.text = tip.added(to: model.text)
        isFieldFocused = true
      }
    case .searching: ShadowLoading(Text("Searching", tableName: "Search"))
    case .failed(let error):
      ShadowContentUnavailable(
        Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: SearchAccessibilityID.failed
      ) {
        Button {
          attempts += 1
        } label: {
          Text("Try Again", tableName: "Search")
        }
        .accessibilityIdentifier(SearchAccessibilityID.tryAgain)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .found where model.hits.isEmpty: SearchNothingFound(model: model)
    case .found: SearchResultsList(model: model, today: day.today) { target, inNewWindow in open(target, inNewWindow: inNewWindow) }
    }
  }

  private func takeCaret(_ requests: Int) {
    guard requests != model.answeredRequests else { return }
    model.answeredRequests = requests
    // A field that is only now coming on screen takes the caret once it is there.
    Task { isFieldFocused = true }
  }

  private func move(_ step: Int) -> KeyPress.Result {
    guard !model.hits.isEmpty else { return .ignored }
    model.moveSelection(by: step)
    if isVoiceOverRunning, let target = model.target, let hit = model.hits.first(where: { $0.id == target.page }) {
      AccessibilityNotification.Announcement(SearchHitView.label(of: target, in: hit)).post()
    }
    return .handled
  }

  private func submit() {
    recents.remember(model.text)
    if let target = model.target { open(target, inNewWindow: false) }
  }

  private func leaveField() {
    if model.selection != nil {
      model.deselect()
    } else if model.text.isEmpty {
      isFieldFocused = false
    } else {
      model.text = ""
    }
  }

  private func open(_ target: SearchTarget, inNewWindow: Bool) {
    guard let hit = model.hits.first(where: { $0.id == target.page }) else { return }
    recents.remember(model.text)
    if inNewWindow, supportsMultipleWindows {
      services.arrival = target.focus.map { WindowArrival(place: hit.destination, focus: $0) }
      openWindow(id: FolioApp.pageWindow, value: hit.destination)
    } else {
      navigator.push(hit.destination)
      if let focus = target.focus { navigator.point(to: focus.block, on: focus.page) }
    }
  }

  private func announce() {
    guard isVoiceOverRunning, model.outcome == .found, model.selection == nil else { return }
    AccessibilityNotification.Announcement(SearchResultsList.count(model.total)).post()
  }
}

nonisolated enum SearchLayout {
  /// Lines of a result stay readable in a wide window.
  static let width: CGFloat = 760
}
