import ShadowText

enum ChatPack {
  static let requestBudget = 24_000
  static let packFloor = 6_000
  static let packMargin = 64
  static let messageAllowance = 2_000

  enum Cap {
    static let story = 3_000
    static let notebook = 2_500
    static let authorNotes = 200
    static let volumes = 1_000
    static let promises = 1_500
    static let inventory = 2_500
    static let chapterIndex = 1_500
    static let handoff = 3_500
    static let latestEnding = 700
    static let latestState = 800
    static let changedSince = 600
    static let progress = 500
  }

  enum FieldCap {
    static let premise = 1_200
    static let field = 150
    static let ending = 300
    static let instructions = 400
  }

  enum InventoryCap {
    static let entities = 800
    static let pages = 550
    static let facts = 450
    static let milestones = 200
  }

  static let notebookLineShare = 3
  static let chapterIndexCount = 40
  static let leftOutNoteTokens = 24
  static let previousEndingTail = 500
  static let sizedSectionMargin = 32
  static let staleLabel = "[STALE — may not match the current plan]"
  static let draftLabel = "[DRAFT — not yet canon]\n"
  static let noBridgeSummary = "(unrestricted chapter — walled off, no approved bridge)"
  static let noApprovedBridge = "Walled off: an unrestricted chapter with no approved bridge for its current text, so nothing from it is available here."

  static let plannerOnly = "PLANNER-ONLY — plan towards it, but never write it into a chapter plan before the one planned as the ending, a page the writer reads, or prose"
  static let endingPlannerOnlyLabel = "Ending (\(plannerOnly))"
  static let endingQuestionPlannerOnlyLabel = "Ending question (\(plannerOnly))"
  static let laterVolumeGoalLabel = "Goal (PLANNER-ONLY — a later volume: keep it out of plans and pages for the chapters before it)"
}

extension ChatPack {
  static func makeSection(
    _ key: String, _ content: String, tier: ChatPackTier, sourceRefs: [String] = [], segment: ChatPackSegment = .volatile
  ) -> ChatPackSection {
    let rendered = renderSection(key, content)
    return ChatPackSection(key: key, tier: tier, segment: segment, tokens: countTokens(rendered), truncated: false, sourceRefs: sourceRefs, rendered: rendered)
  }

  static func fitToCap(_ section: ChatPackSection, cap: Int) -> ChatPackSection {
    guard section.tokens > cap else { return section }
    let split = section.rendered.jsIndexOf("\n\n")
    let heading = split == -1 ? "" : section.rendered.jsSlice(0, split + 2)
    let body = split == -1 ? section.rendered : section.rendered.jsSlice(split + 2)
    let room = max(0, cap - countTokens(heading) - sizedSectionMargin)
    var fitted = section
    fitted.rendered = heading + truncateAtParagraph(body, maxTokens: room).text
    fitted.tokens = countTokens(fitted.rendered)
    fitted.truncated = true
    return fitted
  }

  static func capped(
    _ key: String, _ content: String, tier: ChatPackTier, cap: Int, segment: ChatPackSegment, required: Bool = false, priority: Int? = nil
  ) -> ChatPackSection {
    var section = fitToCap(makeSection(key, content, tier: tier, segment: segment), cap: cap)
    section.required = required
    section.priority = priority
    return section
  }

  static func clipped(_ text: String, maxTokens: Int) -> String {
    let cut = truncateAtParagraph(text, maxTokens: maxTokens)
    return cut.truncated ? "\(cut.text) […]" : cut.text
  }

  static func fitLines(_ lines: [String], maxTokens: Int, leftOut: String) -> String {
    var kept: [String] = []
    var used = 0
    for line in lines {
      let cost = countTokens(line) + 1
      if used + cost > maxTokens - leftOutNoteTokens { break }
      kept.append(line)
      used += cost
    }
    let omitted = lines.count - kept.count
    return omitted > 0 ? (kept + ["(+\(omitted) more \(leftOut))"]).joined(separator: "\n") : kept.joined(separator: "\n")
  }

  static func present(_ text: String?) -> String? {
    guard let text, !text.isEmpty else { return nil }
    return text
  }
}
