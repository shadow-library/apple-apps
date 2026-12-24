import SwiftUI

public struct ShadowTextEditor: View {
  @Binding private var text: String
  private let selection: Binding<TextSelection?>?
  private let placeholder: Text
  private let label: Text?
  private let identifier: String?
  private let limit: Int?
  private let minHeight: CGFloat?
  let maxHeight: CGFloat?
  private let counter: (ShadowCharacterCount) -> Text

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.legibilityWeight) private var legibilityWeight

  /// `label` and `identifier` go on the text view alone: set on the editor from outside, they also reach the counter, which the Mac then finds first.
  public init(
    text: Binding<String>, selection: Binding<TextSelection?>? = nil, placeholder: Text, label: Text? = nil, identifier: String? = nil, limit: Int? = nil,
    minHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, counter: @escaping (ShadowCharacterCount) -> Text
  ) {
    _text = text
    self.selection = selection
    self.placeholder = placeholder
    self.label = label
    self.identifier = identifier
    self.limit = limit
    self.minHeight = minHeight
    self.maxHeight = maxHeight
    self.counter = counter
  }

  private var count: ShadowCharacterCount { ShadowCharacterCount(text: text, limit: limit) }
  private var horizontalInset: CGFloat { 5 }
  private var verticalInset: CGFloat { ShadowDensity.current == .touch ? 8 : 0 }
  private var lineSpacing: CGFloat { Spacing.space05 }
  private var ruler: ShadowTextRuler { ShadowTextRuler(dynamicTypeSize: dynamicTypeSize, legibilityWeight: legibilityWeight, lineSpacing: lineSpacing) }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      editor
        .shadowFieldChrome(kind: .multiline, leading: EmptyView(), trailing: EmptyView(), isInvalid: count.isOverLimit)
      counterLabel
    }
  }

  private var editor: some View {
    ShadowTextEditorLayout(text: text, ruler: ruler, insets: CGSize(width: horizontalInset, height: verticalInset), minHeight: minHeight ?? 0, maxHeight: maxHeight) {
      textView
        .scrollContentBackground(.hidden)
        .scrollDisabled(maxHeight == nil)
        .shadowFont(.body)
        .lineSpacing(lineSpacing)
        .foregroundStyle(ShadowColor.textPrimary)
        .accessibilityLabel(label ?? placeholder)
        .shadowIdentifier(identifier)
        .background {
          if maxHeight == nil { ShadowCaretReveal(selection: selection?.wrappedValue).accessibilityHidden(true) }
        }
      if text.isEmpty {
        placeholder
          .shadowFont(.body)
          .foregroundStyle(ShadowColor.textPlaceholder)
          .padding(.horizontal, horizontalInset)
          .padding(.vertical, verticalInset)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, -horizontalInset)
  }

  @ViewBuilder
  private var textView: some View {
    if let selection {
      TextEditor(text: $text, selection: selection)
    } else {
      TextEditor(text: $text)
    }
  }

  @ViewBuilder
  private var counterLabel: some View {
    let count = count
    if limit != nil {
      if count.isOverLimit {
        ShadowValidationMessage(counter(count))
      } else {
        counter(count)
          .shadowFont(.footnote)
          .monospacedDigit()
          .foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }
}
