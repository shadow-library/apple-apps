import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A card with the Money screens' heading.
struct MoneyCard<Accessory: View, Content: View>: View {
  let title: Text
  let identifier: String?
  let accessory: Accessory
  let content: Content
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(_ title: Text, identifier: String? = nil, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
    self.title = title
    self.identifier = identifier
    self.accessory = accessory()
    self.content = content()
  }

  var body: some View {
    ShadowCard {
      content
    } header: {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          heading
          accessory.cardLinks()
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
          heading
          Spacer(minLength: Spacing.space2)
          accessory.cardLinks()
        }
      }
    }
  }

  @ViewBuilder
  private var heading: some View {
    let heading = title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
    if let identifier { heading.accessibilityIdentifier(identifier) } else { heading }
  }
}

extension MoneyCard where Accessory == EmptyView {
  init(_ title: Text, identifier: String? = nil, @ViewBuilder content: () -> Content) {
    self.init(title, identifier: identifier, accessory: { EmptyView() }, content: content)
  }
}

struct MoneyProse: View {
  let text: Text

  init(_ text: Text) {
    self.text = text
  }

  var body: some View {
    text.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
  }
}

/// A fact in a card: its name beside it, or above it at the accessibility text sizes, where side by side would break words.
struct MoneyDetailRow: View {
  let label: Text
  let value: Text
  let identifier: String
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let isStacked = dynamicTypeSize.isAccessibilitySize
    let layout =
      isStacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space05)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.space3))
    layout {
      label.foregroundStyle(ShadowColor.textPrimary)
      if !isStacked { Spacer(minLength: 0) }
      value.foregroundStyle(ShadowColor.textSecondary).multilineTextAlignment(isStacked ? .leading : .trailing)
    }
    .shadowFont(.body)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(identifier)
  }
}

/// What a loading or failed read shows in place of a screen.
enum MoneyLayout {
  /// An iPhone's content width, which every card is drawn for, so an iPad in landscape fits two columns beside the sidebar.
  static let columnMinWidth: CGFloat = 360
}

struct MoneyLoadState<Value: Sendable & Equatable, Content: View>: View {
  let state: Loadable<Value>
  let content: (Value) -> Content

  init(_ state: Loadable<Value>, @ViewBuilder content: @escaping (Value) -> Content) {
    self.state = state
    self.content = content
  }

  var body: some View {
    switch state {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel(Text("Loading", tableName: "Money"))
        .accessibilityIdentifier(MoneyAccessibilityID.stateLoading)
    case .failed(let error):
      ShadowContentUnavailable(Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: MoneyAccessibilityID.stateFailed)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .loaded(let value):
      content(value)
    }
  }
}

struct ExpenseRowContent: Equatable {
  let title: String
  /// Nil when the title already is the category.
  let category: String?
  let symbol: String
  let date: String
  let shortDate: String
  let amount: String
  /// Said only when no budget counts the expense.
  let warning: String?
  let hasReceipt: Bool
  let refund: String?
  let spoken: String

  init(_ row: ExpenseRow, locale: Locale) {
    let expense = row.expense
    let categoryName = MoneyLabels.categoryName(expense.category, label: row.categoryLabel)
    symbol = MoneyLabels.categorySymbol(expense.category)
    title = expense.note ?? expense.merchant ?? row.chargeName ?? categoryName
    category = title == categoryName ? nil : categoryName
    date = MoneyDates.text(expense.occurredOn, locale: locale)
    shortDate = MoneyDates.text(expense.occurredOn, locale: locale, showsYear: false)
    hasReceipt = expense.receipt != nil
    refund = row.refund.map { RefundLabels.badge($0, currency: expense.currency, locale: locale) }
    amount = MoneyText.formatted(expense.amountMinor, expense.currency, locale: locale)
    warning = row.budget == nil ? String(localized: "In no budget", table: "Money") : nil
    let spokenAmount = MoneyText.spoken(expense.amountMinor, expense.currency, locale: locale)
    let receiptNote = hasReceipt ? String(localized: "Receipt attached", table: "Money") : nil
    spoken = [title, category, date, spokenAmount, refund, warning, receiptNote].compactMap(\.self).joined(separator: ", ")
  }
}

/// How much of its date a row shows, given what is above it: the year goes under a period's name, the whole date under a day's header.
enum ExpenseRowDate {
  case full
  case withoutYear
  case hidden
}

struct ExpenseRowView: View {
  let content: ExpenseRowContent
  var date = ExpenseRowDate.full
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    if dynamicTypeSize.isAccessibilitySize {
      stacked
    } else {
      ShadowListRow(
        title: Text(verbatim: content.title),
        subtitle: subtitle,
        caption: content.hasReceipt ? Text("Receipt attached", tableName: "Money") : nil,
        accessory: .chevron
      ) {
        ShadowSymbolTile(systemImage: content.symbol)
      } trailing: {
        VStack(alignment: .trailing, spacing: Spacing.space05) {
          Text(verbatim: content.amount).shadowFont(.body).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
          if let refund = content.refund {
            ShadowBadge(Text(verbatim: refund))
          }
          if let warning = content.warning {
            Text(verbatim: warning).shadowFont(.caption).foregroundStyle(ShadowColor.warningText)
          }
        }
      }
      .shadowListRowSingleLineTitle()
    }
  }

  private var subtitle: Text? {
    let shownDate: String? =
      switch date {
      case .full: content.date
      case .withoutYear: content.shortDate
      case .hidden: nil
      }
    let parts = [content.category, shownDate].compactMap(\.self)
    return parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: " · "))
  }

  private var stacked: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ShadowListRow(
        title: Text(verbatim: content.title),
        subtitle: subtitle,
        caption: content.hasReceipt ? Text("Receipt attached", tableName: "Money") : nil,
        accessory: .chevron
      )
      Text(verbatim: content.amount).shadowFont(.headline).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
      if let refund = content.refund {
        ShadowBadge(Text(verbatim: refund))
      }
      if let warning = content.warning {
        Text(verbatim: warning).shadowFont(.subheadline).foregroundStyle(ShadowColor.warningText)
      }
    }
    .padding(.vertical, Spacing.space2)
  }
}

struct MoneyFailureMessage: View {
  let failure: PresentedError
  let identifier: String

  var body: some View {
    ShadowValidationMessage(failure.text, identifier: identifier).moneyFailureSpeech(failure)
  }
}

extension View {
  func moneyFailureSpeech(_ failure: PresentedError) -> some View {
    accessibilityLabel(Text(verbatim: failure.headline))
      .accessibilityValue(failure.detail.map { Text("Error code \($0)", tableName: "Money") } ?? Text(verbatim: ""))
  }
}

/// A day picked in the device's calendar and kept as the civil date.
struct LocalDatePicker: View {
  let title: Text
  let identifier: String
  @Binding var date: LocalDate
  let earliest: LocalDate?
  let latest: LocalDate?

  var body: some View {
    DatePicker(selection: binding, in: range, displayedComponents: .date) { title }.accessibilityIdentifier(identifier)
  }

  private var binding: Binding<Date> {
    Binding(get: { MoneyDates.pickerDate(date) }, set: { if let day = MoneyDates.localDate($0) { date = day } })
  }

  private var range: ClosedRange<Date> {
    let lower = earliest.map(MoneyDates.pickerDate) ?? .distantPast
    let upper = latest.map(MoneyDates.pickerDate) ?? .distantFuture
    return min(lower, upper)...max(lower, upper)
  }
}

/// A number typed at the trailing edge of its form row. A tap selects all of it, since iOS may put the caret before a trailing-aligned number, where typing
/// 3000 over 20 makes 300020.
struct MoneyNumberRow: View {
  @Binding var text: String
  let prompt: Text
  let label: Text
  let identifier: String
  var hint = Text(verbatim: "")
  @State private var selection: TextSelection?
  @FocusState private var isFocused: Bool

  var body: some View {
    MoneyFieldRow(label: label) {
      TextField(text: $text, selection: $selection, prompt: prompt.shadowPrompt()) { label }
        .monospacedDigit()
        .autocorrectionDisabled()
        #if os(iOS)
          .keyboardType(.decimalPad)
        #endif
        .accessibilityHint(hint)
        .accessibilityIdentifier(identifier)
        .focused($isFocused)
        .onChange(of: isFocused) { _, focused in
          guard focused, !text.isEmpty else { return }
          Task { selection = TextSelection(range: text.startIndex..<text.endIndex) }
        }
    }
  }
}

/// A form row naming its field, since on iPhone a text field in a form shows only what it holds.
struct MoneyFieldRow<Field: View>: View {
  let label: Text
  @ViewBuilder let field: Field

  var body: some View {
    LabeledContent {
      field.labelsHidden().multilineTextAlignment(.trailing)
    } label: {
      label
    }
  }
}

/// The amount field: what was typed, read in the owner's locale, with the refusal under it, which the keyboard would otherwise cover.
struct MoneyAmountField: View {
  @Binding var text: String
  let currency: CurrencyCode
  let issue: String?
  let identifier: String
  let issueIdentifier: String
  var label = Text("Amount", tableName: "Money")
  @Environment(MoneyFormScroller.self) private var scroller: MoneyFormScroller?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      MoneyNumberRow(text: $text, prompt: Text(verbatim: "0"), label: label, identifier: identifier, hint: Text(verbatim: currency.code))
      if let issue { ShadowValidationMessage(Text(verbatim: issue), identifier: issueIdentifier) }
    }
    .id(issueIdentifier)
    .onChange(of: issue == nil) { _, isValid in
      if !isValid { scroller?.scroll(to: issueIdentifier, at: .center) }
    }
  }
}

extension View {
  func dangerLabel() -> some View { modifier(DangerLabel()) }

  /// Text links in a card, reachable over a full tap target while the line keeps its height.
  @ViewBuilder
  func cardLinks() -> some View {
    #if os(iOS)
      buttonStyle(CardLinkStyle())
    #else
      self
    #endif
  }

  @ViewBuilder
  func accessibilityHint(_ hint: Text, when condition: Bool) -> some View {
    if condition { accessibilityHint(hint) } else { self }
  }
}

/// A destructive button's label in a form row, where the system red is too light to read.
private struct DangerLabel: ViewModifier {
  @Environment(\.isEnabled) private var isEnabled

  func body(content: Content) -> some View {
    content.foregroundStyle(isEnabled ? AnyShapeStyle(ShadowColor.dangerText) : AnyShapeStyle(.tertiary))
  }
}

#if os(iOS)
  private struct CardLinkStyle: ButtonStyle {
    private static let outset = Spacing.space3

    func makeBody(configuration: Configuration) -> some View {
      configuration.label
        .foregroundStyle(.tint)
        .opacity(configuration.isPressed ? 0.4 : 1)
        .contentShape(Rectangle().inset(by: -Self.outset))
    }
  }
#endif
