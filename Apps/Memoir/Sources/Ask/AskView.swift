import MemoirCore
import ShadowAI
import ShadowAppShell
import ShadowDesignSystem
import ShadowStore
import SwiftUI

struct AskView: View {
  let context: MemoirScreenContext
  @Environment(MemoirInsights.self) private var insights
  @Environment(AIServices.self) private var ai

  init(context: MemoirScreenContext) {
    self.context = context
  }

  var body: some View {
    if let access = insights.access(for: context) {
      AskScreen(context: context, access: access, consents: .live(ai: ai, store: context.stores.main))
    } else {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).shadowScreen(.root)
    }
  }
}

struct AskScreen: View {
  @State private var model: AskModel
  @State private var generation = 0
  @Environment(AIServices.self) private var ai
  @Environment(\.horizontalSizeClass) private var sizeClass
  private let context: MemoirScreenContext

  init(context: MemoirScreenContext, access: InsightAccess, consents: InsightConsents) {
    self.context = context
    _model = State(initialValue: AskModel(context: context, access: access, consents: consents))
  }

  var body: some View {
    content
      .navigationTitle(Text("Ask", tableName: "Ask"))
      .task(id: generation) { await model.run() }
      .onChange(of: ai.settings) { Task { await model.refreshSetup() } }
      .aiConsentSheet($model.consentPrompt, services: ai, store: context.stores.main) { Task { await model.consentAllowed() } }
  }

  @ViewBuilder
  private var content: some View {
    switch model.board {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).shadowScreen(.root)
    case .failed(let error):
      ShadowContentUnavailable(
        Text("Your questions couldn’t be read", tableName: "Ask"), systemImage: "exclamationmark.triangle", message: error.text, identifier: AskAccessibilityID.loadFailure
      ) {
        Button {
          generation += 1
        } label: {
          Text("Try Again", tableName: "Ask")
        }
        .accessibilityIdentifier(AskAccessibilityID.retry)
      }
      .accessibilityElement(children: .contain)
      .fillingSurface()
      .shadowScreen(.root)
    case .loaded(let board):
      loaded(board)
    }
  }

  private func loaded(_ board: AskBoard) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        Text(
          "Ask one question about your own history and read the answer here. There is no chat, and nothing is read until you say it may be.", tableName: "Ask"
        )
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
        if model.setup == .noProvider { AskProviderCallout(store: context.stores.main) { Task { await model.refreshSetup() } } }
        AskConsentCard(model: model)
        AskComposer(model: model)
        if let notice = model.notice { AskNoticeView(notice: notice) { model.notice = nil } }
        if let active = board.active { AskActiveCard(request: active, model: model) }
        if let spend = model.spend { AskSpendCard(spend: spend) }
        ForEach(board.results, id: \.id) { result in AskResultCard(result: result, request: board.request(for: result)) }
        if !board.requests.isEmpty { AskHistoryCard(requests: board.requests) }
        AskScheduleCard(schedule: board.schedule, model: model)
        AskGuidance()
      }
      .padding(sizeClass == .compact ? Spacing.space4 : Spacing.space6)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .shadowScreen(.root)
  }
}

struct AskProviderCallout: View {
  let store: VaultStore
  let recheck: () -> Void

  var body: some View {
    ShadowCallout(
      Text("Connect an AI provider first", tableName: "Ask"),
      message: Text(
        "Memoir answers with your own Anthropic or OpenRouter key. Add one in AI settings, or choose a model there for OpenRouter; nothing is sent until you allow it.",
        tableName: "Ask"),
      intent: .info, systemImage: "key"
    ) {
      ShadowFlowLayout(spacing: Spacing.space3) {
        AISettingsButton(store: store) { _ in EmptyView() }
          .accessibilityIdentifier(AskAccessibilityID.providerSettings)
        Button(action: recheck) { Text("Check Again", tableName: "Ask") }
          .accessibilityIdentifier(AskAccessibilityID.providerRecheck)
        TryDemoButton()
          .accessibilityIdentifier(AskAccessibilityID.providerDemo)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(AskAccessibilityID.providerCallout)
  }
}

struct AskConsentCard: View {
  let model: AskModel

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        Text("Each kind of data is a separate decision, withdrawable on its own. Withdrawing one leaves it out of every later question.", tableName: "Ask")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
        ForEach(AskConsentKind.allCases, id: \.self) { kind in
          Toggle(isOn: binding(kind)) {
            VStack(alignment: .leading, spacing: Spacing.space1) {
              kind.title.shadowFont(.body)
              kind.detail.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
            }
          }
          .disabled(model.setup == .checking || model.setup == .noProvider)
          .accessibilityIdentifier(AskAccessibilityID.consent(kind.identifier))
        }
      }
    } header: {
      AskCardHeader(Text("What Memoir may send", tableName: "Ask"))
    }
  }

  private func binding(_ kind: AskConsentKind) -> Binding<Bool> {
    Binding(
      get: { model.setup.granted.contains(kind) },
      set: { allowed in Task { allowed ? await model.requestConsent(kind) : await model.withdraw(kind) } })
  }
}

extension AskConsentKind {
  var identifier: String {
    switch self {
    case .call: "call"
    case .journal: "journal"
    case .health: "health"
    }
  }

  var title: Text {
    switch self {
    case .call: Text("Your quests, progress and logs", tableName: "Ask")
    case .journal: Text("Journal reflections and reasons", tableName: "Ask")
    case .health: Text("Health data — a separate decision", tableName: "Ask")
    }
  }

  var detail: Text {
    switch self {
    case .call: Text("Quests and their history, your hero’s progress, money, meals, side quests and general metrics. Needed for any answer.", tableName: "Ask")
    case .journal: Text("The text you write when you reflect, and the reason you attach to a miss. Off by default.", tableName: "Ask")
    case .health:
      Text("Weight, sleep, heart rate, steps and workouts. Off by default and independent of the others.", tableName: "Ask")
    }
  }
}

struct AskComposer: View {
  @Bindable var model: AskModel
  @FocusState private var isQuestionFocused: Bool

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        ShadowTextEditor(
          text: $model.question,
          placeholder: Text("Why do Thursdays keep failing, and what would you change about next week?", tableName: "Ask"),
          label: Text("Your question", tableName: "Ask"), identifier: AskAccessibilityID.question, limit: InsightQuestion.maximumLength, minHeight: 96
        ) { _ in
          Text("\(model.questionLength) of \(InsightQuestion.maximumLength)", tableName: "Ask")
        }
        .disabled(model.isSubmitting)
        .focused($isQuestionFocused)
        HStack(spacing: Spacing.space3) {
          Button {
            isQuestionFocused = false
            Task { await model.submit() }
          } label: {
            if model.isSubmitting { ProgressView() } else { Text("Ask", tableName: "Ask") }
          }
          .buttonStyle(.borderedProminent)
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!model.canSubmit)
          .accessibilityIdentifier(AskAccessibilityID.submit)
          Button {
            model.question = ""
          } label: {
            Text("Clear", tableName: "Ask")
          }
          .disabled(model.isSubmitting || model.question.isEmpty)
          .accessibilityIdentifier(AskAccessibilityID.clear)
        }
        Text("What Memoir may read is decided by your consents, not by this question.", tableName: "Ask")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
        if model.asksBeforeReading {
          Text("Asking opens a request to allow your quests, progress and logs first. Nothing is read if you decline.", tableName: "Ask")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(AskAccessibilityID.consentNote)
        }
      }
    } header: {
      AskCardHeader(Text("Ask a question", tableName: "Ask"))
    }
  }
}

extension AskNotice {
  fileprivate var isFailure: Bool {
    if case .failure = self { return true }
    return false
  }
}

struct AskNoticeView: View {
  let notice: AskNotice
  let dismiss: () -> Void

  var body: some View {
    banner.accessibilityElement(children: .contain).accessibilityIdentifier(notice.isFailure ? AskAccessibilityID.noticeFailure : AskAccessibilityID.notice)
  }

  @ViewBuilder
  private var banner: some View {
    switch notice {
    case .queued:
      ShadowCallout(Text("Asked. The answer will be here when it’s ready.", tableName: "Ask"), intent: .success, dismiss: dismissal, identifier: AskAccessibilityID.noticeCallout) {
        EmptyView()
      }
    case .alreadyRunning:
      ShadowCallout(Text("That question is already being answered.", tableName: "Ask"), intent: .info, dismiss: dismissal, identifier: AskAccessibilityID.noticeCallout) {
        EmptyView()
      }
    case .cancelled:
      ShadowCallout(Text("That question was canceled.", tableName: "Ask"), intent: .neutral, dismiss: dismissal, identifier: AskAccessibilityID.noticeCallout) { EmptyView() }
    case .waitingForSpend(let decision):
      ShadowCallout(AskSpendCard.capText(decision), intent: .warning, dismiss: dismissal, identifier: AskAccessibilityID.noticeCallout) { EmptyView() }
    case .failure(let error):
      ShadowCallout(
        Text(verbatim: error.headline), message: error.detail.map { Text(verbatim: $0) }, intent: .danger, dismiss: dismissal, identifier: AskAccessibilityID.noticeCallout
      ) { EmptyView() }
    }
  }

  private var dismissal: ShadowCalloutDismiss { ShadowCalloutDismiss(Text("Dismiss", tableName: "Ask"), action: dismiss) }
}

struct AskActiveCard: View {
  let request: InsightRequest
  let model: AskModel

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        HStack(spacing: Spacing.space2) {
          ShadowBadge(AskCopy.label(request.status), intent: AskCopy.intent(request.status)).accessibilityIdentifier(AskAccessibilityID.activeStatus)
          if request.status == .running { ProgressView().controlSize(.small) }
        }
        AskCopy.title(request).shadowFont(.headline)
        AskCopy.body(request.status).foregroundStyle(ShadowColor.textSecondary)
        if case .failed(let code) = request.status {
          Text(verbatim: AskCopy.failure(code: code).headline).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        actions
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(AskAccessibilityID.activeCard)
  }

  @ViewBuilder
  private var actions: some View {
    let busy = model.acting.contains(request.job)
    switch request.status {
    case .running:
      cancel.disabled(busy)
    case .queued:
      HStack(spacing: Spacing.space3) {
        askAgain.disabled(busy)
        cancel.disabled(busy)
      }
    case .failed, .cancelled:
      askAgain.disabled(busy)
    case .succeeded:
      EmptyView()
    }
  }

  private var cancel: some View {
    Button(role: .destructive) {
      Task { await model.cancel(request) }
    } label: {
      Text("Cancel the Request", tableName: "Ask")
    }
    .accessibilityIdentifier(AskAccessibilityID.activeStop)
  }

  /// A queued request whose attempt ran on a device that went away starts here once its lease has lapsed.
  private var askAgain: some View {
    Button {
      Task { await model.retry(request) }
    } label: {
      Text("Ask It Again", tableName: "Ask")
    }
    .buttonStyle(.borderedProminent)
    .accessibilityIdentifier(AskAccessibilityID.activeRetry)
  }
}

struct AskSpendCard: View {
  let spend: AskSpend

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        row(Text("Today", tableName: "Ask"), spent: spend.summary.estimatedToday, limit: spend.limits.daily)
        row(Text("This month", tableName: "Ask"), spent: spend.summary.estimatedMonth, limit: spend.limits.monthly)
        if let pending = Self.pendingLine(spend.summary) {
          Text(verbatim: pending)
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
        }
        if spend.decision != .allowed {
          Self.capText(spend.decision).shadowFont(.footnote).foregroundStyle(ShadowColor.warningText).accessibilityIdentifier(AskAccessibilityID.spendCap)
        }
      }
    } header: {
      AskCardHeader(Text("AI spend", tableName: "Ask"))
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(AskAccessibilityID.spendCard)
  }

  private func row(_ title: Text, spent: Cost, limit: Cost?) -> some View {
    LabeledContent {
      if let limit {
        Text("\(AskCopy.money(spent)) of \(AskCopy.money(limit))", tableName: "Ask")
      } else {
        Text(verbatim: AskCopy.money(spent))
      }
    } label: {
      title
    }
    .accessibilityElement(children: .combine)
  }

  /// The totals above already count these calls at the estimate, so the card agrees with the cap that holds a question.
  static func pendingLine(_ summary: SpendSummary) -> String? {
    guard summary.pendingCalls > 0 else { return nil }
    guard summary.estimateBasis != .nothingPriced else {
      return String(localized: "\(summary.pendingCalls) calls waiting for their price, not counted yet: no call has a price to estimate them from.", table: "Ask")
    }
    return String(localized: "\(summary.pendingCalls) calls waiting for their price, counted at about \(AskCopy.money(summary.pendingCallEstimate)) each.", table: "Ask")
  }

  static func capText(_ decision: SpendDecision) -> Text {
    switch decision {
    case .allowed: Text(verbatim: "")
    case .dailyLimitReached(_, let limit):
      Text(
        "Today’s AI spend, with any call still waiting for its price counted at an estimate, has reached its limit of \(AskCopy.money(limit)). Questions wait until tomorrow or until you raise it in AI settings.",
        tableName: "Ask")
    case .monthlyLimitReached(_, let limit):
      Text(
        "This month’s AI spend, with any call still waiting for its price counted at an estimate, has reached its limit of \(AskCopy.money(limit)). Questions wait until next month or until you raise it in AI settings.",
        tableName: "Ask")
    }
  }
}

struct AskResultCard: View {
  let result: InsightResultEntry
  let request: InsightRequest?
  @Environment(MemoirModules.self) private var modules: MemoirModules?

  private var suggestions: [InsightSuggestion] {
    AskSuggestionLink.offered(result.suggestions) { modules?.shows($0) ?? true }
  }

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        Text(meta).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        finding(Text("Answer", tableName: "Ask"), result.answer)
        ForEach(Array(result.patterns.enumerated()), id: \.offset) { index, pattern in
          finding(Text("Pattern \(index + 1)", tableName: "Ask"), pattern)
        }
        if let note = result.limitationNote, !note.isEmpty {
          finding(Text("What this answer could not see", tableName: "Ask"), note)
        }
        if !suggestions.isEmpty { suggestionList }
      }
    } header: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        (request.map(AskCopy.title) ?? Text(verbatim: result.question)).shadowFont(.headline)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(AskAccessibilityID.result(result.id.uuidString))
  }

  private var meta: AttributedString {
    let ready = Date(timeIntervalSince1970: Double(result.createdMillis) / 1000).formatted(date: .abbreviated, time: .shortened)
    guard let cost = request?.cost else { return AttributedString(String(localized: "Ready \(ready)", table: "Ask")) }
    let price =
      cost.pendingCalls > 0
      ? String(localized: "\(AskCopy.money(cost.cost)) so far, price still arriving", table: "Ask") : AskCopy.money(cost.cost)
    return AttributedString(String(localized: "Ready \(ready) · cost \(price)", table: "Ask"))
  }

  private func finding(_ heading: Text, _ body: String) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      heading.shadowFont(.subheadline)
      Text(verbatim: body).textSelection(.enabled)
    }
  }

  private var suggestionList: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text("Suggestions", tableName: "Ask").shadowFont(.subheadline)
      Text("Nothing changes until you edit the quest yourself.", tableName: "Ask").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      ForEach(Array(suggestions.enumerated()), id: \.offset) { _, suggestion in
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text(verbatim: suggestion.text)
          NavigationLink(value: AskSuggestionLink.route(for: suggestion)) {
            AskSuggestionLink.label(for: suggestion)
          }
          .accessibilityIdentifier(AskAccessibilityID.suggestion("\(result.id.uuidString)-\(suggestion.quest.uuidString)-\(suggestion.kind.rawValue)"))
        }
      }
    }
  }
}

/// Where the owner takes a suggestion by hand: the quest builder for a change to its fields, a copy of it to split it, its detail to pause it.
enum AskSuggestionLink {
  static func offered(_ suggestions: [InsightSuggestion], shows: (MemoirRoute) -> Bool) -> [InsightSuggestion] {
    suggestions.filter { shows(route(for: $0)) }
  }

  static func route(for suggestion: InsightSuggestion) -> MemoirRoute {
    switch suggestion.kind {
    case .known(.shiftTime), .known(.adjustDuration), .known(.adjustStrictness), .known(.adjustReminder): .quest(.edit(suggestion.quest))
    case .known(.splitQuest): .quest(.duplicate(suggestion.quest))
    case .known(.pauseQuest), .unknown: .quest(.detail(suggestion.quest))
    }
  }

  static func label(for suggestion: InsightSuggestion) -> Text {
    switch route(for: suggestion) {
    case .quest(.edit): Text("Edit the quest", tableName: "Ask")
    case .quest(.duplicate): Text("Make a copy to split it", tableName: "Ask")
    default: Text("Open the quest", tableName: "Ask")
    }
  }
}

struct AskHistoryCard: View {
  let requests: [InsightRequest]
  @State private var expanded = false
  private static let preview = 5

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        ForEach(expanded ? requests : Array(requests.prefix(Self.preview))) { request in
          HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
            ShadowBadge(AskCopy.label(request.status), intent: AskCopy.intent(request.status))
            AskCopy.title(request).lineLimit(2)
            Spacer(minLength: 0)
            if let started = request.startedMillis {
              Text(Date(timeIntervalSince1970: Double(started) / 1000), format: .dateTime.day().month().hour().minute())
                .shadowFont(.footnote)
                .foregroundStyle(ShadowColor.textSecondary)
            }
          }
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(AskAccessibilityID.history(request.job.key.rawValue))
        }
        if requests.count > Self.preview {
          Button {
            expanded.toggle()
          } label: {
            expanded ? Text("Show the Latest \(Self.preview)", tableName: "Ask") : Text("Show All \(requests.count)", tableName: "Ask")
          }
          .accessibilityIdentifier(AskAccessibilityID.historyToggle)
        }
      }
    } header: {
      AskCardHeader(Text("Result history", tableName: "Ask"))
    }
  }
}

struct AskScheduleCard: View {
  let schedule: InsightScheduleRecord?
  let model: AskModel
  @State private var question = ""
  @State private var time = Date()
  @State private var editing = false

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        if let schedule, schedule.active, !editing {
          Text(verbatim: schedule.question).accessibilityIdentifier(AskAccessibilityID.scheduleQuestion)
          Text("Asked every night at \(Self.timeText(schedule.minuteOfDay)), the next time Memoir is open after it.", tableName: "Ask")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
          HStack(spacing: Spacing.space3) {
            Button {
              start(from: schedule)
            } label: {
              Text("Change", tableName: "Ask")
            }
            .accessibilityIdentifier(AskAccessibilityID.scheduleChange)
            Button(role: .destructive) {
              Task { await model.clearSchedule() }
            } label: {
              Text("Turn Off", tableName: "Ask")
            }
            .accessibilityIdentifier(AskAccessibilityID.scheduleTurnOff)
          }
        } else if editing {
          TextField(text: $question, axis: .vertical) { Text("The question to ask every night", tableName: "Ask") }
            .accessibilityIdentifier(AskAccessibilityID.scheduleQuestion)
          DatePicker(selection: $time, displayedComponents: .hourAndMinute) { Text("Time", tableName: "Ask") }
            .accessibilityIdentifier(AskAccessibilityID.scheduleTime)
          HStack(spacing: Spacing.space3) {
            Button {
              Task {
                if await model.setSchedule(question: question, minuteOfDay: Self.minute(of: time)) { editing = false }
              }
            } label: {
              Text("Save", tableName: "Ask")
            }
            .disabled(!(1...InsightQuestion.maximumLength).contains(question.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count))
            .accessibilityIdentifier(AskAccessibilityID.scheduleSave)
            Button {
              editing = false
            } label: {
              Text("Cancel", tableName: "Ask")
            }
            .accessibilityIdentifier(AskAccessibilityID.scheduleCancel)
          }
        } else {
          Text("Ask one standing question every night, answered the next time Memoir is open on any of your devices.", tableName: "Ask")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
          Button {
            start(from: schedule)
          } label: {
            Text("Set a Nightly Question", tableName: "Ask")
          }
          .accessibilityIdentifier(AskAccessibilityID.scheduleSet)
        }
      }
    } header: {
      AskCardHeader(Text("Nightly summary", tableName: "Ask"))
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(AskAccessibilityID.scheduleCard)
  }

  private func start(from schedule: InsightScheduleRecord?) {
    question = schedule?.question ?? ""
    time = Self.date(minute: schedule?.minuteOfDay ?? InsightScheduleRecord.defaultMinuteOfDay)
    editing = true
  }

  static func minute(of date: Date) -> Int {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
  }

  static func date(minute: Int) -> Date {
    Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
  }

  static func timeText(_ minute: Int) -> String {
    date(minute: minute).formatted(date: .omitted, time: .shortened)
  }
}

struct AskCardHeader: View {
  let title: Text

  init(_ title: Text) {
    self.title = title
  }

  var body: some View {
    title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
  }
}

struct AskGuidance: View {
  var body: some View {
    ShadowCard {
      Text(
        "Answers read patterns in your logs and nothing more. They are not a therapist or a crisis service. If something heavier is going on, please reach a person — a local helpline or someone you trust — rather than this screen.",
        tableName: "Ask"
      )
      .shadowFont(.footnote)
    } header: {
      AskCardHeader(Text("If you are struggling", tableName: "Ask"))
    }
  }
}

#Preview {
  if let context = try? MemoirScreenContext.inMemory() {
    let ai = AIServices.memoir(defaults: UserDefaults(suiteName: "memoir.ask.preview") ?? .standard)
    let access = MemoirInsights.access(stores: context.stores, clock: context.clock, ai: ai, trustedClock: nil)
    NavigationStack { AskScreen(context: context, access: access, consents: .live(ai: ai, store: context.stores.main)) }
      .environment(ai)
      .shadowTheme()
  }
}
