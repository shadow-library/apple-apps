import Foundation
import NovelForgeCore
import Observation
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowDesignSystem
import ShadowJobs
import ShadowStore
import SwiftUI

struct PlanStart: View {
  let context: NovelContext
  let model: PlanStartModel
  let presenter: ChatCardsPresenter
  /// The cards no message came after.
  let cards: [PlanStartCardPlace]
  let isBusy: Bool
  @Environment(JobRuntimes.self) private var runtimes
  @Environment(AIServices.self) private var services
  @State private var reread = 0
  @State private var stopping: ChapterJobLine?
  @State private var failure: PresentedError?
  @State private var gate = ProviderGate()
  @State private var awaitsConsent = false

  private static let fallbackClock = LeaseClock(trusted: nil)
  static let cardsAnchor = "plan-start-cards"

  var body: some View {
    @Bindable var model = model
    let runtime = runtimes.existing(for: context.store)
    let clock = runtime?.clock ?? Self.fallbackClock
    content(runtime: runtime)
      .task(id: reread) { await model.observe(now: clock.now()) }
      .task(id: model.state.value?.changesAt) {
        guard let changesAt = model.state.value?.changesAt else { return }
        let delay = max(0, changesAt.timeIntervalSince(clock.now().date))
        guard (try? await Task.sleep(for: .seconds(delay) + .milliseconds(1))) != nil else { return }
        reread += 1
      }
      .shadowAlert(Text("Discard this plan?", tableName: "PlanCard"), isPresented: isDiscarding, presenting: presenter.discarding) { card in
        Button(role: .destructive) {
          Task { await card.discard() }
        } label: {
          Text("Discard", tableName: "PlanCard")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(ChatAccessibilityID.planDiscardConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Keep It", tableName: "PlanCard")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(ChatAccessibilityID.planDiscardCancel)
      } message: { _ in
        Text("Nothing in it becomes the chapter’s plan. You can plan the chapter again.", tableName: "PlanCard")
      }
      .shadowAlert(Text("Stop planning?", tableName: "PlanCard"), isPresented: isStopping, presenting: stopping) { line in
        Button(role: .destructive) {
          failure = nil
          Task { failure = await runtime?.cancel(line.job) }
        } label: {
          Text("Stop Job", tableName: "PlanCard")
        }
        Button(role: .cancel) {
        } label: {
          Text("Keep It", tableName: "PlanCard")
        }
      } message: { _ in
        Text("It stops on every device. You can plan the chapter again later.", tableName: "PlanCard")
      }
      .providerGate(gate, services: services, store: context.store) { runtime?.consentAllowed() }
      .aiProviderSheet(isPresented: $model.needsProvider, services: services) { makePlan() }
      .onChange(of: runtime?.consentNeeded != nil) { _, needed in
        guard needed, awaitsConsent, let request = runtime?.consentNeeded else { return }
        awaitsConsent = false
        gate.ask(request)
      }
      .onChange(of: model.state.value?.isPlanning) { previous, planning in
        if previous == true && planning == false { awaitsConsent = false }
      }
  }

  private func content(runtime: JobRuntime?) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      switch model.state {
      case .loading:
        EmptyView()
      case .failed(let error):
        ShadowCallout(Text("Planning the next chapter is unavailable", tableName: "PlanCard"), message: error.text, intent: .warning) {
          Button {
            reread += 1
          } label: {
            Text("Try Again", tableName: "PlanCard")
          }
        }
      case .loaded(let snapshot):
        loaded(snapshot, runtime: runtime)
      }
    }
  }

  @ViewBuilder
  private func loaded(_ snapshot: PlanStartSnapshot, runtime: JobRuntime?) -> some View {
    if let next = snapshot.next {
      if model.isOpen {
        panel(next, runtime: runtime)
      } else if snapshot.offersChip(isBusy: isBusy) {
        chip(next)
      }
    } else {
      note(Text("Which chapter comes next can’t be read on this device right now.", tableName: "PlanCard"))
    }
    jobLines(snapshot, runtime: runtime)
    if snapshot.cardsUnavailable {
      note(Text("Plans waiting on you are not up to date on this device yet.", tableName: "PlanCard"))
    }
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ForEach(cards) { card in PlanStartCard(card: card, model: model, presenter: presenter) }
    }
    .id(Self.cardsAnchor)
    if let failure {
      ShadowCallout(Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .warning) { EmptyView() }
    }
  }

  private func chip(_ next: Int) -> some View {
    Button {
      failure = nil
      model.open()
    } label: {
      Label {
        Text("Plan chapter \(next)", tableName: "PlanCard")
      } icon: {
        Image(systemName: "list.bullet.rectangle")
      }
    }
    .buttonStyle(.bordered)
    .accessibilityIdentifier(ChatAccessibilityID.planStartChip)
  }

  private func panel(_ next: Int, runtime: JobRuntime?) -> some View {
    @Bindable var model = model
    return VStack(alignment: .leading, spacing: Spacing.space3) {
      Text("What happens in chapter \(next)", tableName: "PlanCard").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
      TextField(text: $model.direction, prompt: Text("Optional. She sells the lamp, and regrets it by nightfall.", tableName: "PlanCard").shadowPrompt(), axis: .vertical) {
        Text("What happens in chapter \(next)", tableName: "PlanCard")
      }
      .lineLimit(2...5)
      .shadowField()
      .disabled(model.isRequesting)
      ShadowButtonRow(spacing: Spacing.space2) {
        Button {
          failure = nil
          makePlan()
        } label: {
          Text("Make the Plan", tableName: "PlanCard")
        }
        .buttonStyle(.shadowProminent)
        .accessibilityIdentifier(ChatAccessibilityID.planStartMake)
        Button {
          model.close()
        } label: {
          Text("Not Now", tableName: "PlanCard")
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier(ChatAccessibilityID.planStartNotNow)
        if model.isRequesting { ProgressView().controlSize(.small) }
      }
      .disabled(model.isRequesting)
      note(Text("No directions, no questions — straight to a plan card.", tableName: "PlanCard"))
      if let refusal = model.refusal {
        ShadowCallout(Text(verbatim: refusal.headline), message: refusal.detail.map { Text(verbatim: $0) }, intent: .warning) { EmptyView() }
      }
    }
    .padding(Spacing.space4)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ShadowColor.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.borderSubtle))
  }

  @ViewBuilder
  private func jobLines(_ snapshot: PlanStartSnapshot, runtime: JobRuntime?) -> some View {
    let status = ChapterWorkspaceStatus(
      row: nil, jobs: .available(snapshot.jobs), placements: snapshot.placements, replica: context.store.replica, standing: runtime?.standing ?? .starting)
    ForEach(status.lines) { line in
      ShadowCallout(JobDisplay.title(line.kind), message: JobDisplay.message(line), intent: JobDisplay.intent(line)) {
        if let runtime { actions(line, runtime: runtime) }
      }
      if runtime?.needsAppOpen(line.job) == true { note(ContinuedProcessingText.keepOpen) }
    }
    if snapshot.jobsUnavailable {
      note(Text("Whether a plan is being made can’t be read on this device right now.", tableName: "PlanCard"))
    }
  }

  @ViewBuilder
  private func actions(_ line: ChapterJobLine, runtime: JobRuntime) -> some View {
    if !line.actions.isEmpty {
      HStack(spacing: Spacing.space2) {
        ForEach(line.actions, id: \.self) { action in
          button(action, line: line, runtime: runtime)
        }
      }
      .disabled(runtime.pending.contains(line.job))
    }
  }

  @ViewBuilder
  private func button(_ action: ChapterJobLine.Action, line: ChapterJobLine, runtime: JobRuntime) -> some View {
    switch action {
    case .runHere:
      Button {
        startingHere(.runHere(line.job), on: runtime)
      } label: {
        JobDisplay.runHere
      }
      .accessibilityIdentifier(line.identifier(action, on: .planStart))
    case .resume:
      Button {
        startingHere(.resume(line.job), on: runtime)
      } label: {
        JobDisplay.resume
      }
      .accessibilityIdentifier(line.identifier(action, on: .planStart))
    case .allow:
      Button {
        failure = nil
        gate.ask(runtime.consentNeeded)
      } label: {
        Text("Review Permission…", tableName: "PlanCard")
      }
      .accessibilityIdentifier(line.identifier(action, on: .planStart))
    case .cancel:
      Button(role: .destructive) {
        stopping = line
      } label: {
        if line.isRunning { Text("Stop", tableName: "PlanCard") } else { Text("Cancel", tableName: "PlanCard") }
      }
      .accessibilityIdentifier(line.identifier(action, on: .planStart))
    case .tryAgain:
      Button {
        startingHere(.tryAgain(line.job), on: runtime)
      } label: {
        Text("Try Again", tableName: "PlanCard")
      }
      .accessibilityIdentifier(line.identifier(action, on: .planStart))
    case .retryRead:
      EmptyView()
    }
  }

  static func awaitsAnswer(_ messages: [ChatTranscriptMessage]) -> Bool {
    awaitsAnswer(
      marks: messages.compactMap { message in
        message.record.map { record in
          ChatTurnMark(position: message.position, isAuthor: record.role == .known(.user), asks: record.role == .known(.assistant) ? record.questionCard != nil : nil)
        }
      })
  }

  static func awaitsAnswer(marks: [ChatTurnMark]) -> Bool {
    guard let latest = marks.filter({ $0.asks != nil }).max(by: { $0.position < $1.position }), latest.asks == true else { return false }
    return !marks.contains { $0.isAuthor && $0.position > latest.position }
  }

  private func startingHere(_ start: JobLineStart, on runtime: JobRuntime) {
    failure = nil
    Task { await gate.start(start, on: runtime, services: services) { failure = $0 } }
  }

  private func makePlan() {
    let runtime = runtimes.existing(for: context.store)
    Task {
      guard await model.plan(using: requester(runtime), providerReady: services.isReady(toStart: .plan, on: runtime)) else { return }
      guard let request = runtime?.consentNeeded else {
        awaitsConsent = true
        return
      }
      gate.ask(request)
    }
  }

  private func requester(_ runtime: JobRuntime?) -> PlanStartModel.Requester? {
    guard let engine = runtime?.engine else { return nil }
    return { request async throws(ChapterPlanError) in try await engine.requestPlan(request) }
  }

  private func note(_ text: Text) -> some View {
    text.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
  }

  private var isDiscarding: Binding<Bool> {
    Binding(get: { presenter.discarding != nil }, set: { if !$0 { presenter.discarding = nil } })
  }

  private var isStopping: Binding<Bool> {
    Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } })
  }
}

struct PlanStartCard: View {
  let card: PlanStartCardPlace
  let model: PlanStartModel
  let presenter: ChatCardsPresenter

  var body: some View {
    ChatProposalCard(model: model.card(card.proposal), presenter: presenter)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(ChatAccessibilityID.planStartCard(card.proposal))
  }
}

nonisolated struct PlanStartCardPlace: Equatable, Identifiable, Sendable {
  let proposal: UUID
  let staged: HLCTimestamp

  var id: UUID { proposal }

  /// The cards by the position in `messages` they come before; those newer than every message are under `messages.count`.
  static func grouped(_ cards: [PlanStartCardPlace], among messages: [HLCTimestamp]) -> [Int: [PlanStartCardPlace]] {
    Dictionary(grouping: cards) { card in messages.firstIndex { $0 > card.staged } ?? messages.count }
  }
}

/// The next chapter, its plan jobs and those still open for chapters passed since, and the plan cards waiting with no chat, read in one transaction.
nonisolated struct PlanStartSnapshot: Equatable, Sendable {
  /// Nil while the chapters' derived state is faulted here.
  let next: Int?
  let jobs: [ChapterJob]
  let placements: JobPlacements
  /// The next chapter's jobs, or the novel's job activity, are faulted here: the lines shown may be missing some.
  let jobsUnavailable: Bool
  /// A plan job for the next chapter is queued or running.
  let isPlanning: Bool
  let changesAt: Date?
  /// Pending and conflicted chapter_plan cards with no chat, oldest staged first.
  let cards: [PlanStartCardPlace]
  let cardsUnavailable: Bool

  static func load(novel: UUID, replica: ReplicaID, now: LeaseInstant, in transaction: ReadTransaction) throws -> PlanStartSnapshot {
    let next = try ChapterList.load(novel, in: transaction).rows.value.map(Self.nextWritable)
    let chapterJobs = try next.map { try ChapterJobs.load(ChapterJobsQuery(novel: novel, chapter: $0, now: now), in: transaction) }
    var jobs = (chapterJobs?.jobs.value ?? []).filter { $0.kind == .known(.plan) }
    let isPlanning = jobs.contains(where: Self.isOpen)
    var changes = [chapterJobs?.changesAt].compactMap { $0 }
    let activity = try JobActivity.load(JobActivityQuery(novel: novel, now: now), in: transaction).entries
    let open = (activity.value ?? []).filter { $0.kind == .known(.plan) && [.queued, .running].contains($0.status.phase) }
    for chapter in Set(open.compactMap(\.chapter)).subtracting([next].compactMap { $0 }).sorted() {
      let other = try ChapterJobs.load(ChapterJobsQuery(novel: novel, chapter: chapter, now: now), in: transaction)
      changes += [other.changesAt].compactMap { $0 }
      jobs += (other.jobs.value ?? []).filter { $0.kind == .known(.plan) && Self.isOpen($0) }
    }
    let placements = try JobPlacements.load(JobPlacementQuery(jobs: jobs.map(\.job), replica: replica, now: now), in: transaction)
    changes += [placements.changesAt].compactMap { $0 }
    let waiting = try ChatWaitingOnYou.load(novel, in: transaction).contents
    let plans = ((waiting.value?.cards ?? []) + (waiting.value?.conflicted ?? [])).filter { $0.session == .none && $0.state.kind == .known(.chapterPlan) }
    let cards = plans.sorted { $0.state.staged == $1.state.staged ? $0.state.ref < $1.state.ref : $0.state.staged < $1.state.staged }.map {
      PlanStartCardPlace(proposal: $0.state.proposal, staged: $0.state.staged)
    }
    return PlanStartSnapshot(
      next: next, jobs: jobs, placements: placements, jobsUnavailable: chapterJobs?.jobs.isUnavailable == true || activity.isUnavailable, isPlanning: isPlanning,
      changesAt: changes.min(), cards: cards, cardsUnavailable: waiting.isUnavailable)
  }

  func offersChip(isBusy: Bool) -> Bool { next != nil && !isBusy && !isPlanning }

  private static func isOpen(_ job: ChapterJob) -> Bool { [.queued, .running].contains(job.status.phase) }

  static func nextWritable(_ rows: [ChapterRow]) -> Int {
    ChapterSequence.nextWritable(draftChapters: rows.filter { $0.stage != .planned }.map(\.chapter), finalizedChapters: rows.filter { $0.stage == .final }.map(\.chapter))
  }
}

/// A transcript message as the chip reads it: its place, whether the author wrote it, and for Forge's replies whether it asked a question.
nonisolated struct ChatTurnMark: Equatable, Sendable {
  let position: Int
  let isAuthor: Bool
  let asks: Bool?
}

@MainActor
@Observable
final class PlanStartModel {
  typealias Requester = @Sendable (ChapterPlanJobRequest) async throws(ChapterPlanError) -> ChapterPlanReceipt

  let context: NovelContext
  private(set) var isOpen = false
  var direction = ""
  private(set) var isRequesting = false
  var needsProvider = false
  private(set) var refusal: PresentedError?
  private(set) var cards: [PlanStartCardPlace] = []
  @ObservationIgnored private var cardModels: [UUID: ChatProposalCardModel] = [:]
  private let observer = ReadObserver<PlanStartSnapshot>()

  init(context: NovelContext) {
    self.context = context
  }

  var state: Loadable<PlanStartSnapshot> { observer.state }

  func observe(now: LeaseInstant) async {
    let (store, novel) = (context.store, context.novel)
    let replica = store.replica
    await observer.run(
      { store.observeReads { transaction in try PlanStartSnapshot.load(novel: novel, replica: replica, now: now, in: transaction) } },
      onValue: { [weak self] snapshot in self?.keep(snapshot.cards) })
  }

  private func keep(_ waiting: [PlanStartCardPlace]) {
    cards += waiting.filter { !cards.contains($0) }
  }

  func card(_ proposal: UUID) -> ChatProposalCardModel {
    if let known = cardModels[proposal] { return known }
    let model = ChatProposalCardModel(proposal: proposal, context: context, writer: CoreChatProposalWriter(context: context))
    cardModels[proposal] = model
    return model
  }

  func open() {
    isOpen = true
    refusal = nil
  }

  func close() {
    isOpen = false
    refusal = nil
  }

  @discardableResult
  func plan(using requester: Requester?, providerReady: Bool = true) async -> Bool {
    guard !isRequesting, let chapter = state.value?.next else { return false }
    guard let requester else {
      refusal = JobsErrors.notRunningHere
      return false
    }
    guard providerReady else {
      needsProvider = true
      return false
    }
    let words = direction.trimmingCharacters(in: .whitespacesAndNewlines)
    let steer: ChapterPlanSteer = words.isEmpty ? .none : .author(words)
    isRequesting = true
    refusal = nil
    defer { isRequesting = false }
    do throws(ChapterPlanError) {
      _ = try await requester(ChapterPlanJobRequest(novel: context.novel, chapter: chapter, steer: steer))
      isOpen = false
      direction = ""
      return true
    } catch {
      refusal = PlanCardErrors.presented(error)
      return false
    }
  }
}
