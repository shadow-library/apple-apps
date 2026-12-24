import FolioCore
import Foundation
import Observation
import ShadowDesignSystem
import SwiftUI

/// One formula while it is typed. The names it uses are those from when the editor opened, so that a rename meanwhile breaks nothing.
@MainActor
@Observable
final class FormulaEditing {
  let property: PropertyID
  @ObservationIgnored private let model: DatabaseModel
  @ObservationIgnored private let text: FormulaText
  @ObservationIgnored private let checker: FormulaChecker
  @ObservationIgnored private let original: String

  var typed: String { didSet { if typed != oldValue { read() } } }
  var selection: SwiftUI.TextSelection? { didSet { if selection != oldValue { complete() } } }
  private(set) var check: FormulaCheck
  private(set) var suggestions: [FormulaCompletion.Item] = []
  private(set) var call: FormulaCompletion.Call?
  private(set) var highlighted = 0
  @ObservationIgnored private var range = 0..<0

  init(_ property: PropertyID, in properties: [PropertyRecord], model: DatabaseModel) {
    self.property = property
    self.model = model
    let own: [FieldKey] = [.title, .tags, .created, .edited]
    text = FormulaText(properties.map { FormulaField($0) } + own.map { FormulaField($0, named: DatabaseWords.name(of: $0)) })
    checker = FormulaChecker(text, for: property)
    let shown = text.displayed(properties.first { $0.id == property }?.config.formula ?? "")
    original = shown
    typed = model.window.unfinishedFormulas[property] ?? shown
    check = checker.check(model.window.unfinishedFormulas[property] ?? shown)
    selection = TextSelection(insertionPoint: typed.endIndex)
    complete()
  }

  var isChanged: Bool { typed != original }
  var canSave: Bool { check.stored != nil }

  private func read() {
    check = checker.check(typed)
    complete()
  }

  /// In UTF-16, as the formula engine counts. Nil while several characters are selected.
  private var caret: Int? {
    guard case .selection(let range)? = selection?.indices, range.isEmpty, range.lowerBound <= typed.endIndex else { return nil }
    return range.lowerBound.utf16Offset(in: typed)
  }

  private func complete() {
    guard let caret else {
      suggestions = []
      call = nil
      return
    }
    let completion = FormulaCompletion(typed, caret: caret, text: text)
    range = completion.range
    call = completion.call
    let items = completion.items.filter { $0.subject != .property(.property(property)) }
    if items != suggestions { highlighted = 0 }
    suggestions = Array(items.prefix(Self.listed))
  }

  private static let listed = 40

  func move(_ step: Int) -> Bool {
    guard !suggestions.isEmpty, suggestions.indices.contains(highlighted + step) else { return false }
    highlighted += step
    return true
  }

  func acceptHighlighted() -> Bool {
    guard suggestions.indices.contains(highlighted) else { return false }
    accept(suggestions[highlighted])
    return true
  }

  func accept(_ item: FormulaCompletion.Item) {
    guard let replaced = FormulaPlace.indices(range, in: typed) else { return }
    let caret = range.lowerBound + item.caret
    var new = typed
    new.replaceSubrange(replaced, with: item.insertion)
    selection = nil
    typed = new
    if let place = FormulaPlace.indices(caret..<caret, in: new) { selection = TextSelection(insertionPoint: place.lowerBound) }
  }

  /// Shows where an issue is.
  func select(_ issue: FormulaIssue) {
    guard let place = FormulaPlace.indices(issue.range, in: typed) else { return }
    selection = place.isEmpty ? TextSelection(insertionPoint: place.lowerBound) : TextSelection(range: place)
  }

  /// A few characters around an issue, to find it by.
  func excerpt(of issue: FormulaIssue) -> String {
    guard let place = FormulaPlace.indices(issue.range, in: typed) else { return "" }
    return String(typed[place].prefix(40))
  }

  /// Saves what can be saved. What has a mistake waits for the next time the editor opens, and the property keeps the formula it had.
  func finish() {
    model.window.unfinishedFormulas[property] = nil
    guard isChanged else { return }
    guard let stored = check.stored else {
      model.window.unfinishedFormulas[property] = typed
      model.window.say(
        LocalizedStringResource("The formula has a mistake. The property keeps the last one that worked.", table: "Database"), systemImage: "exclamationmark.triangle",
        intent: .warning)
      return
    }
    model.configure(property) { $0.formula = stored }
  }
}

/// What a formula gives for one row.
nonisolated struct FormulaPreview: Sendable, Equatable {
  let title: String
  let value: ComputedValue
  let lookup: DatabaseLookup

  static func load(_ stored: String, for row: PageID, _ context: DatabaseContext, in reads: IndexReads) throws(FolioError) -> FormulaPreview? {
    guard let detail = try RowDetail.load(row, context: context, in: reads) else { return nil }
    let title = try reads.page(row)?.title ?? ""
    let formulaRow = FormulaRow(
      today: context.today, minute: context.minute,
      value: { key in key == .title ? .text(title) : detail[key]?.value ?? .error(FormulaFault.absentProperty.rawValue) },
      optionName: { detail.lookup.option($0)?.name }, pageTitle: { detail.lookup.page($0)?.title }, tagName: { detail.lookup.tag($0)?.name })
    return FormulaPreview(title: title, value: FormulaEngine.compile(stored).value(for: formulaRow), lookup: detail.lookup)
  }
}
