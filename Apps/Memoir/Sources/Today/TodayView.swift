import Combine
import MemoirCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct TodayView: View {
  @State private var model: TodayViewModel
  @State private var game: MoneyGameModel
  @State private var savings: SavingsModel
  @State private var presets: ExpensePresetsModel
  @State private var logger: ExpensePresetLogger
  @State private var asking: ExpensePresetEntry?
  @State private var toasts = ShadowToastCenter()
  @Environment(MemoirModules.self) private var modules: MemoirModules?
  @Environment(MemoirNavigator.self) private var navigator: MemoirNavigator?

  init(context: MemoirScreenContext) {
    _model = State(initialValue: TodayViewModel(context: context))
    _game = State(initialValue: MoneyGameModel(context: context))
    _savings = State(initialValue: SavingsModel(context: context))
    _presets = State(initialValue: ExpensePresetsModel(context: context))
    _logger = State(initialValue: ExpensePresetLogger(context: context))
  }

  /// Today exists only with Quests, so Hero is on: money in the game needs only Money.
  private var showsMoney: Bool { modules?.selection.contains(.money) ?? true }

  var body: some View {
    TodayScreen(model: model, game: showsMoney ? game : nil, savings: showsMoney ? savings : nil, presets: showsMoney ? shownPresets : nil, toasts: toasts)
      .expensePresetQuantitySheet($asking, logger: logger) { navigator?.push(.money(.newExpenseFrom($0))) }
      .shadowToastPresenter(toasts)
      .onChange(of: showsMoney) { if !showsMoney { asking = nil } }
      .task(id: showsMoney) {
        guard showsMoney else { return }
        await game.run()
      }
      .task(id: showsMoney) {
        guard showsMoney else { return }
        await savings.run()
      }
      .task(id: showsMoney) {
        guard showsMoney else { return }
        await presets.run()
      }
  }

  private var shownPresets: TodayPresets {
    TodayPresets(entries: TodayPresets.shown(presets.presets.state.value ?? []), logger: logger) { outcome in
      switch outcome {
      case .asksQuantity(let entry): asking = entry
      case .opensForm(let prefill): navigator?.push(.money(.newExpenseFrom(prefill)))
      case .logged, .confirmRelog, .ignored, .failed: return
      }
    }
  }
}

private struct TodayScreen: View {
  let model: TodayViewModel
  let game: MoneyGameModel?
  let savings: SavingsModel?
  let presets: TodayPresets?
  let toasts: ShadowToastCenter
  @State private var presentation: QuestActionPresentation?
  @State private var isKeepingRecovery = false
  @State private var generation = 0
  @State private var comingBackDismissedOn: String?
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.undoManager) private var undoManager

  init(model: TodayViewModel, game: MoneyGameModel?, savings: SavingsModel?, presets: TodayPresets?, toasts: ShadowToastCenter) {
    self.model = model
    self.game = game
    self.savings = savings
    self.presets = presets
    self.toasts = toasts
    _comingBackDismissedOn = State(initialValue: ComingBackDismissal(defaults: model.context.defaults).dismissedOn)
  }

  var body: some View {
    Group {
      switch model.state {
      case .loading:
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      case .failed(let error):
        ShadowContentUnavailable(Text("Today couldn’t be read", tableName: "Today"), kind: .error, message: error.text, identifier: TodayAccessibilityID.screenFailed) {
          Button {
            generation += 1
          } label: {
            Text("Try Again", tableName: "Today")
          }
          .accessibilityIdentifier(TodayAccessibilityID.screenRetry)
        }
        .accessibilityElement(children: .contain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      case .loaded(let snapshot):
        loaded(snapshot)
      }
    }
    .navigationTitle(Text(MemoirDestination.today.title))
    .shadowScreen(.root)
    .task(id: generation) { await model.observe() }
    .onChange(of: toasts.current?.id, initial: true) { TodayUndo.sync(toasts, with: undoManager) }
    .onDisappear { TodayUndo.clear(toasts, in: undoManager) }
    .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
      comingBackDismissedOn = ComingBackDismissal(defaults: model.context.defaults).dismissedOn
    }
    .sheet(item: $presentation) { presentation in
      QuestActionSheet(host: model, presentation: presentation, dayLabel: dayLabel(for: presentation.occurrence), finished: finished)
    }
    .sheet(isPresented: $isKeepingRecovery) {
      TodayRecoverySheet(model: model) { _ in
        toasts.show(ShadowToast(LocalizedStringResource("Recovery quest kept", table: "Today"), intent: .success))
      }
    }
  }

  private func loaded(_ snapshot: TodaySnapshot) -> some View {
    ScrollView {
      TimelineView(.everyMinute) { _ in
        TodayColumnsLayout {
          main(snapshot)
          if sizeClass != .compact { TodayRail(snapshot: snapshot) }
        }
      }
      .padding(Spacing.space4)
    }
    .background(ShadowColor.surfaceApp)
  }

  private func main(_ snapshot: TodaySnapshot) -> some View {
    let board = snapshot.board
    let minutesLeft = model.minutesUntilSleep()
    return VStack(alignment: .leading, spacing: Spacing.space4) {
      Text(verbatim: TodayFormat.dayName(snapshot.today.date)).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(TodayAccessibilityID.screenDayName)
      ForEach(snapshot.notices, id: \.self) { TodayNoticeView(notice: $0) }
      TodayHeroCard(
        hero: snapshot.hero, summary: board.summary, comingBack: board.comingBack, showsCrown: snapshot.hasActiveQuests, money: game?.snapshot)
      if let game { TodayMoneyCards(game: game, savings: savings?.value, presets: presets) }
      if let reason = board.comingBack, reason != .comeback, !ComingBackDismissal.isDismissed(comingBackDismissedOn, on: snapshot.today.date) {
        TodayComingBack(reason: reason)
      }
      if let recovery = board.recovery {
        TodayRecoveryCard(offer: recovery, zone: model.timeZone(), isBusy: model.actions.isCompletingRecovery) { isKeepingRecovery = true }
      }
      switch snapshot.content {
      case .quests:
        TodayQuestList(
          board: board, wakeNote: minutesLeft.map(Self.wakeNote), actions: model.actions, nowMillis: model.nowMillis, complete: complete,
          openActions: { presentation = QuestActionPresentation(occurrence: $0.id, step: .menu) })
      case .nothingDue(let next):
        TodayNothingDue(next: next, today: snapshot.today.date)
      case .firstDay:
        TodayFirstDay()
      }
      if let end = snapshot.dayEnd(minutesUntilSleep: minutesLeft) {
        TodayDayEndCard(end: end)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private static func wakeNote(_ minutes: Int) -> String {
    guard minutes > 0 else { return String(localized: "the wake window has closed", table: "Today") }
    return String(localized: "about \(TodayFormat.duration(minutes: minutes)) of wake window left", table: "Today")
  }

  private func dayLabel(for occurrence: Occurrence) -> String {
    TodayFormat.relativeDay(occurrence.date, from: model.snapshot?.today.date ?? occurrence.date)
  }

  private func complete(_ occurrence: BoardOccurrence) {
    let request = QuestActionRequest.complete(occurrence.id)
    Task {
      let outcome = await model.perform(request)
      TodayToasts.report(outcome, of: request, before: occurrence, model: model, toasts: toasts)
    }
  }

  private func finished(_ completion: QuestActionCompletion) {
    TodayToasts.report(.done(offersUndo: completion.offersUndo), of: completion.request, before: completion.before, model: model, toasts: toasts)
  }
}

@MainActor
enum TodayToasts {
  static func report(_ outcome: QuestActionOutcome, of request: QuestActionRequest, before: BoardOccurrence, model: TodayViewModel, toasts: ShadowToastCenter) {
    let name = QuestActionCopy.name(before.quest)
    switch outcome {
    case .done(let offersUndo):
      let message = QuestActionCopy.success(request, for: before)
      let undo =
        offersUndo
        ? ShadowToastButton(LocalizedStringResource("Undo", table: "Today"), identifier: TodayAccessibilityID.toastUndo) {
          let undo = QuestActionRequest.undo(request.occurrence)
          Task { report(await model.perform(undo), of: undo, before: before, model: model, toasts: toasts) }
        } : nil
      toasts.show(ShadowToast(LocalizedStringResource("\(message)", table: "Today"), intent: .success, action: undo))
    case .failed(let error):
      let message = QuestActionCopy.failure(request.kind, name: name, message: error.headline)
      toasts.show(ShadowToast(LocalizedStringResource("\(message)", table: "Today"), intent: .danger))
    case .unavailable(let reason):
      guard let message = QuestActionCopy.unavailable(reason, for: request.kind) else { return }
      toasts.show(ShadowToast(LocalizedStringResource("\(message)", table: "Today"), intent: .warning))
    case .cancelled:
      return
    }
  }
}

#if DEBUG
  #Preview("Today") {
    if let context = try? MemoirScreenContext.inMemory() {
      NavigationStack { TodayView(context: context) }
        .task { await TodayPreviewData.seed(context) }
        .shadowTheme()
    }
  }
#endif
