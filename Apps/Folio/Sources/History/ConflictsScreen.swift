import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Every text that waits for the owner's choice, page by page.
struct ConflictsScreen: View {
  @Environment(FolioServices.self) private var services

  var body: some View { ConflictsContent(services: services) }
}

/// One page's conflicts. It closes once the last is settled.
struct PageConflictsSheet: View {
  let page: PageID
  @Environment(FolioServices.self) private var services

  var body: some View { PageConflictsContent(page: page, services: services) }
}

private struct ConflictsContent: View {
  @State private var model: ConflictsModel
  @Environment(FolioWindowModel.self) private var window
  @Environment(FolioNavigator.self) private var navigator
  @Environment(FolioServices.self) private var services

  init(services: FolioServices) {
    _model = State(initialValue: ConflictsModel(workspace: services.workspace, editors: services.editors))
  }

  var body: some View {
    ConflictListView(model: model, showsPages: true, today: services.day.today) { item in
      navigator.push(.page(item.page), focus: item.current == nil ? nil : item.block)
    } said: { toast, _ in
      window.toasts.show(toast)
    }
    .navigationTitle(Text("Conflicts", tableName: "History"))
    .shadowScreen(.pushed)
    .historyFailure(model.work)
    .task(id: model.attempts) { await model.observe() }
  }
}

private struct PageConflictsContent: View {
  @State private var model: ConflictsModel
  @State private var toasts = ShadowToastCenter()
  /// Whether there was something to settle, so that an empty sheet says so instead of closing at once.
  @State private var hadItems = false
  @Environment(FolioWindowModel.self) private var window
  @Environment(FolioNavigator.self) private var navigator
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  init(page: PageID, services: FolioServices) {
    _model = State(initialValue: ConflictsModel(page: page, workspace: services.workspace, editors: services.editors))
  }

  var body: some View {
    ConflictListView(model: model, showsPages: false, today: services.day.today) { item in
      dismiss()
      navigator.push(.page(item.page), focus: item.current == nil ? nil : item.block)
    } said: { toast, remains in
      // With the last one settled the sheet closes, and the window under it says it.
      if remains, !model.work.hasGone { toasts.show(toast) } else { window.toasts.show(toast) }
    }
    .shadowToastPresenter(toasts)
    .shadowSheetHeader(
      Text("Conflicts", tableName: "History"), subtitle: model.items.first.map { Text(verbatim: HistoryWords.title($0.pageTitle)) }, contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Done", tableName: "History"), systemImage: "checkmark", identifier: HistoryAccessibilityID.conflictsDone) { dismiss() }
    )
    #if os(macOS)
      .frame(minWidth: 480, idealWidth: 680, minHeight: 360, idealHeight: 560)
      .shadowSheetStyle(.partial)
    #else
      .shadowSheetStyle(.full)
      .presentationSizing(.page)
    #endif
    .historyFailure(model.work)
    .task(id: model.attempts) { await model.observe() }
    .onChange(of: model.items.isEmpty) { _, isEmpty in
      if !isEmpty { hadItems = true } else if hadItems, model.list.state.value != nil { dismiss() }
    }
  }
}

private struct ConflictListView: View {
  let model: ConflictsModel
  let showsPages: Bool
  let today: CivilDate
  let show: (ConflictItem) -> Void
  let said: @MainActor (ShadowToast, _ remains: Bool) -> Void
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    switch model.list.state {
    case .loading:
      ShadowLoading(Text("Loading conflicts", tableName: "History"))
    case .failed(let failure):
      ShadowContentUnavailable(
        Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }, identifier: HistoryAccessibilityID.conflictsFailed
      ) {
        Button {
          model.attempts += 1
        } label: {
          Text("Try Again", tableName: "History")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(HistoryAccessibilityID.conflictsTryAgain)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .loaded(let list) where list.items.isEmpty:
      ShadowContentUnavailable(
        Text("No conflicts", tableName: "History"), systemImage: "checkmark.circle",
        message: Text("When two devices change the same text before they sync, both texts wait here until you choose.", tableName: "History"),
        identifier: HistoryAccessibilityID.conflictsEmpty
      ) {}
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .loaded:
      ScrollView {
        LazyVStack(alignment: .leading, spacing: Spacing.space4) {
          ForEach(model.groups) { group in
            if showsPages || group.items.count > 1 { header(group) }
            ForEach(group.items) { item in
              ConflictCard(item: item, today: today, isBusy: model.work.isBusy, show: { show(item) }, settle: { model.settle([item], $0, in: window, said: said) })
            }
          }
        }
        .frame(maxWidth: 840)
        .padding(Spacing.space4)
        .frame(maxWidth: .infinity)
      }
      .accessibilityIdentifier(HistoryAccessibilityID.conflictsList)
    }
  }

  private func header(_ group: ConflictGroup) -> some View {
    HStack(spacing: Spacing.space2) {
      if showsPages {
        PageIconView(icon: group.icon, variant: .page, side: Spacing.space5).accessibilityHidden(true)
        Text(verbatim: HistoryWords.title(group.title)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(2).accessibilityAddTraits(.isHeader)
      }
      Spacer(minLength: Spacing.space2)
      if group.items.count > 1 {
        Menu {
          ForEach(ConflictChoice.allCases, id: \.self) { choice in
            Button {
              model.settle(group.items, choice, in: window, said: said)
            } label: {
              Text(choice.titleForAll)
            }
            .accessibilityIdentifier(HistoryAccessibilityID.settleAll(group.page, choice))
          }
        } label: {
          Text("Settle All", tableName: "History")
        }
        .fixedSize()
        .disabled(model.work.isBusy)
        .accessibilityIdentifier(HistoryAccessibilityID.settleAll(group.page))
      }
    }
    .frame(minHeight: IconButton.side)
    .padding(.top, Spacing.space2)
  }
}
