import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Find and replace on the page. On a wide window it is one row below the toolbar; on an iPhone it sits above the keyboard, with its buttons below the words.
struct FindBar: View {
  @Bindable var find: FindModel
  let isCompact: Bool
  let replaced: (Int) -> Void
  @State private var showsReplace = false
  @FocusState private var focus: Field?
  @Environment(\.dynamicTypeSize) private var typeSize

  private enum Field {
    case words, replacement
  }

  private var isStacked: Bool { isCompact || typeSize.isAccessibilitySize }

  var body: some View {
    VStack(spacing: Spacing.space2) {
      if isStacked {
        HStack(spacing: Spacing.space2) {
          words
          close
        }
        HStack(spacing: Spacing.space2) {
          options
          count
          Spacer(minLength: 0)
          steps
        }
      } else {
        HStack(spacing: Spacing.space2) {
          options
          words
          count
          steps
          close
        }
      }
      if showsReplace { replacement }
    }
    .padding(Spacing.space2)
    .frame(maxWidth: Self.width)
    .shadowGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space2)
    .frame(maxWidth: .infinity)
    .task(id: find.focusRequests) { focus = .words }
    .onKeyPress(.escape) {
      find.close()
      return .handled
    }
    #if os(macOS)
      .onExitCommand { find.close() }
    #endif
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Find in Page", tableName: "Page"))
    .shadowAnimation(.fast, value: showsReplace)
  }

  private var words: some View {
    field(text: $find.text, Text("Find", tableName: "Page"), PageAccessibilityID.findField)
      .focused($focus, equals: .words)
      .submitLabel(.search)
      .onKeyPress(keys: [.return], phases: .down) { press in
        guard press.modifiers.contains(.shift) else { return .ignored }
        find.previous()
        return .handled
      }
      .onSubmit {
        find.next()
        focus = .words
      }
  }

  private func field(text: Binding<String>, _ title: Text, _ identifier: String) -> some View {
    TextField(text: text, prompt: (title.foregroundStyle(ShadowColor.textPlaceholder)).shadowPrompt()) { title }
      .textFieldStyle(.plain)
      .shadowFont(.body)
      .autocorrectionDisabled()
      #if !os(macOS)
        .textInputAutocapitalization(.never)
      #endif
      .padding(.horizontal, Spacing.space3)
      .frame(minHeight: ShadowMetrics.control(.small))
      .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .accessibilityIdentifier(identifier)
  }

  private var options: some View {
    Menu {
      Group {
        Toggle(isOn: $find.options.matchesCase) { Text("Match Case", tableName: "Page") }.accessibilityIdentifier(PageAccessibilityID.findMatchCase)
        Toggle(isOn: $find.options.wholeWords) { Text("Whole Words", tableName: "Page") }.accessibilityIdentifier(PageAccessibilityID.findWholeWords)
        if find.isEditable {
          Divider()
          Toggle(isOn: $showsReplace) { Text("Replace", tableName: "Page") }.accessibilityIdentifier(PageAccessibilityID.findShowReplace)
        }
      }
      .shadowMenuContent()
    } label: {
      Label {
        Text("Find Options", tableName: "Page")
      } icon: {
        Image(systemName: "slider.horizontal.3")
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: IconButton.side, minHeight: IconButton.side)
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityIdentifier(PageAccessibilityID.findOptions)
  }

  @ViewBuilder
  private var count: some View {
    if let result = find.result, !result.text.isEmpty {
      Group {
        if find.count == 0 {
          Text("No matches", tableName: "Page")
        } else if let position = find.position {
          Text("\(position) of \(find.count)", tableName: "Page")
        } else {
          Text("\(find.count) matches", tableName: "Page")
        }
      }
      .shadowFont(.footnote)
      .monospacedDigit()
      .foregroundStyle(ShadowColor.textSecondary)
      .lineLimit(1)
      .fixedSize()
      .accessibilityAddTraits(.updatesFrequently)
      .accessibilityIdentifier(PageAccessibilityID.findCount)
    }
  }

  private var steps: some View {
    HStack(spacing: 0) {
      IconButton(title: Text("Previous Match", tableName: "Page"), systemImage: "chevron.up", identifier: PageAccessibilityID.findPrevious) { find.previous() }
      IconButton(title: Text("Next Match", tableName: "Page"), systemImage: "chevron.down", identifier: PageAccessibilityID.findNext) { find.next() }
    }
    .disabled(find.count == 0)
  }

  private var close: some View {
    IconButton(title: Text("Close Find", tableName: "Page"), systemImage: "xmark", identifier: PageAccessibilityID.findClose) { find.close() }
  }

  private var replacement: some View {
    let layout = isStacked ? AnyLayout(VStackLayout(alignment: .trailing, spacing: Spacing.space2)) : AnyLayout(HStackLayout(spacing: Spacing.space2))
    return layout {
      field(text: $find.replacement, Text("Replace with", tableName: "Page"), PageAccessibilityID.findReplacement)
        .focused($focus, equals: .replacement)
        .onSubmit {
          find.replace()
          focus = .replacement
        }
      HStack(spacing: Spacing.space2) {
        Button {
          find.replace()
        } label: {
          Text("Replace", tableName: "Page")
        }
        .disabled(!find.canReplace)
        .accessibilityIdentifier(PageAccessibilityID.findReplace)
        Button {
          replaced(find.replaceAll())
        } label: {
          Text("Replace All", tableName: "Page")
        }
        .disabled(!find.canReplaceAll)
        .accessibilityIdentifier(PageAccessibilityID.findReplaceAll)
      }
      .buttonStyle(.shadowBordered)
      .controlSize(.small)
    }
  }

  private static let width: CGFloat = 680
}
