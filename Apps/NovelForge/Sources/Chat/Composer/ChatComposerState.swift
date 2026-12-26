import Foundation
import NovelForgeCore
import Observation

enum ChatComposerMode: CaseIterable, Hashable {
  case editFreely
  case askFirst
  case justDiscuss

  var sessionMode: ChatSessionMode? {
    switch self {
    case .editFreely: .auto
    case .askFirst: .manual
    case .justDiscuss: nil
    }
  }
}

struct ChatReplyOptions: Equatable {
  var thinkDeeper = false
  var unrestricted = false
}

/// How the composer shows Unrestricted: not at all, as a switch that first asks the owner to confirm their age, or as a plain switch.
enum ChatUnrestrictedSwitch: Equatable {
  case hidden
  case gated
  case open
}

struct ChatReplyOffer: Equatable {
  static let none = ChatReplyOffer(thinkDeeper: false, unrestricted: .hidden)

  let thinkDeeper: Bool
  let unrestricted: ChatUnrestrictedSwitch

  init(thinkDeeper: Bool, unrestricted: ChatUnrestrictedSwitch) {
    self.thinkDeeper = thinkDeeper
    self.unrestricted = unrestricted
  }

  init(novel: NovelRecord?, unrestricted offer: UnrestrictedOffer) {
    guard let novel else {
      self = .none
      return
    }
    let unrestricted: ChatUnrestrictedSwitch =
      switch offer {
      case _ where novel.contentMode.known != .standard: .hidden
      case .offered: .open
      case .needsAgeConfirmation: .gated
      case .notInThisBuild, .needsModel, .uncoveredLanguage: .hidden
      }
    self.init(thinkDeeper: novel.costTier.known != .performant, unrestricted: unrestricted)
  }

  var isEmpty: Bool { !thinkDeeper && unrestricted == .hidden }
}

enum ChatPassageAddition: Equatable {
  case added
  case replaced
  case full
}

@MainActor
@Observable
final class ChatComposerState {
  private(set) var chips: [ChatPassageChip] = [] {
    didSet { chipsChanged?() }
  }
  @ObservationIgnored var chipsChanged: (() -> Void)?
  var proseEdits = false
  var justDiscussing = false
  var replyOptions = ChatReplyOptions()
  var draftMode = ChatSessionMode.auto
  private(set) var switching: ChatSessionMode?
  private(set) var focusRequest = 0

  var passages: [ChatTurnPassage] { chips.map(\.passage) }

  var hasStaleChips: Bool { chips.contains(where: \.isStale) }

  var isFull: Bool { chips.count >= ChatPassageChip.limit }

  func add(_ chip: ChatPassageChip) -> ChatPassageAddition {
    if let index = chips.firstIndex(where: { $0.id == chip.id }) {
      chips[index] = chip
      return .replaced
    }
    guard !isFull else { return .full }
    chips.append(chip)
    return .added
  }

  func restore(_ kept: [ComposerDraft.Passage]) {
    chips = kept.map { ChatPassageChip($0) }
  }

  func requestFocus() {
    focusRequest += 1
  }

  func remove(_ id: ChatPassageChip.ID) {
    chips.removeAll { $0.id == id }
  }

  func mode(in session: ChatSessionMode) -> ChatComposerMode {
    if justDiscussing { return .justDiscuss }
    return (switching ?? session) == .manual ? .askFirst : .editFreely
  }

  func canChangeMode(isLocked: Bool, isRunning: Bool, isSending: Bool) -> Bool {
    !isLocked && !isRunning && !isSending && switching == nil
  }

  func choices(offer: ChatReplyOffer) -> ChatTurnChoices {
    ChatTurnChoices(
      thinksDeeper: replyOptions.thinkDeeper && offer.thinkDeeper, contentMode: replyOptions.unrestricted && offer.unrestricted == .open ? .unrestricted : nil,
      justDiscussing: justDiscussing, proseEdits: proseEdits)
  }

  func sent(_ passages: [ChatTurnPassage]) {
    let taken = Set(passages.map(ChatPassageChip.id(of:)))
    chips.removeAll { taken.contains($0.id) }
    replyOptions = ChatReplyOptions()
  }

  func refused(_ error: ChatTurnError) {
    guard case .unrestrictedUnavailable = error else { return }
    replyOptions.unrestricted = false
  }

  /// A withdrawn age confirmation turns Unrestricted off, so confirming again later does not bring back a choice made before.
  func ageConfirmationWithdrawn() {
    replyOptions.unrestricted = false
  }

  func markStale(_ sent: [ChatTurnPassage], unresolved: [Int]) {
    let marked = unresolved.isEmpty ? sent : unresolved.filter(sent.indices.contains).map { sent[$0] }
    let ids = Set(marked.map(ChatPassageChip.id(of:)))
    for index in chips.indices where ids.contains(chips[index].id) { chips[index].isStale = true }
  }

  func adopt(_ opening: ChatComposerState) {
    if chips.isEmpty { chips = opening.chips }
    proseEdits = opening.proseEdits
    justDiscussing = opening.justDiscussing
    replyOptions = opening.replyOptions
    opening.chips = []
    opening.startOver()
  }

  func startOver() {
    proseEdits = false
    justDiscussing = false
    replyOptions = ChatReplyOptions()
    draftMode = .auto
  }

  func choose(_ mode: ChatComposerMode, current: ChatSessionMode, save: ((ChatSessionMode) async -> Bool)?) async {
    let wasDiscussing = justDiscussing
    justDiscussing = mode == .justDiscuss
    guard let wanted = mode.sessionMode, wanted != current else { return }
    guard let save else {
      draftMode = wanted
      return
    }
    switching = wanted
    let saved = await save(wanted)
    switching = nil
    if !saved { justDiscussing = wasDiscussing }
  }
}
