import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A place in the workspace, chosen from its tree or by typing. The arrow keys move the choice while the field has the focus, so that Return can go to the sheet.
struct PagePicker: View {
  @Binding var selection: PageContainer
  /// Pages that cannot be chosen, with everything inside them.
  var excluding: Set<PageID> = []
  var places = PickerPlaces.pages
  /// False while the list does not show the choice, which must not be taken then.
  var isSettled = Binding.constant(true)
  /// Called when the owner points at a place, which says more than moving the choice.
  var onPick: () -> Void = {}
  /// For Return in the field, in a sheet that is confirmed by it; else it picks.
  var onReturn: (() -> Void)?
  @Environment(FolioServices.self) private var services

  var body: some View {
    PagePickerList(selection: $selection, isSettled: isSettled, excluding: excluding, places: places, onPick: onPick, onReturn: onReturn ?? onPick, services: services)
      .padding(.horizontal, OutlineRow.isTouch ? Spacing.space4 : 0)
      .padding(.vertical, OutlineRow.isTouch ? Spacing.space2 : 0)
  }
}

private struct PagePickerList: View {
  @Binding var selection: PageContainer
  @Binding var isSettled: Bool
  let excluding: Set<PageID>
  let places: PickerPlaces
  let onPick: () -> Void
  let onReturn: () -> Void
  @State private var model: PagePickerModel
  /// Counted, since the field's own action may be older than what has been found.
  @State private var returns = 0
  @FocusState private var isFocused: Bool
  @Environment(\.layoutDirection) private var direction

  init(
    selection: Binding<PageContainer>, isSettled: Binding<Bool>, excluding: Set<PageID>, places: PickerPlaces, onPick: @escaping () -> Void, onReturn: @escaping () -> Void,
    services: FolioServices
  ) {
    _selection = selection
    _isSettled = isSettled
    self.excluding = excluding
    self.places = places
    self.onPick = onPick
    self.onReturn = onReturn
    _model = State(initialValue: PagePickerModel(services: services))
  }

  var body: some View {
    let lines = model.lines(places, excluding: excluding)
    VStack(spacing: Spacing.space2) {
      field(lines)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(lines) { line in row(line).id(line.id) }
            if lines.isEmpty { Text("No page matches", tableName: "Workspace").foregroundStyle(ShadowColor.textSecondary).padding(Spacing.space6) }
          }
          .padding(Spacing.space1)
        }
        .background(ShadowColor.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.borderSubtle) }
        .frame(minHeight: Self.minimumHeight, idealHeight: Self.idealHeight)
        .onChange(of: selection) { _, selection in proxy.scrollTo(selection) }
        .onAppear {
          model.reveal(selection)
          proxy.scrollTo(selection, anchor: .center)
        }
      }
    }
    .task(id: model.query) {
      await model.search(places, excluding: excluding)
      guard !Task.isCancelled else { return }
      if let first = model.found?.first { selection = first.container } else { model.reveal(selection) }
    }
    .onChange(of: model.isSettled, initial: true) { _, settled in isSettled = settled }
  }

  private func field(_ lines: [PickerPlace]) -> some View {
    TextField(Text("Find a page", tableName: "Workspace"), text: $model.query)
      .focused($isFocused)
      .autocorrectionDisabled()
      .submitLabel(.done)
      .onSubmit { returns += 1 }
      .onChange(of: returns) { if model.isSettled { onReturn() } }
      .onKeyPress(.downArrow) { move(by: 1, in: lines) }
      .onKeyPress(.upArrow) { move(by: -1, in: lines) }
      .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
        guard model.query.isEmpty, let line = lines.first(where: { $0.container == selection }), let page = line.page, line.hasChildren else { return .ignored }
        let opens = (press.key == .rightArrow) == (direction == .leftToRight)
        guard opens != line.isOpen else { return .ignored }
        model.setOpen(opens, page.id)
        return .handled
      }
      .shadowField(isFocused: isFocused, identifier: LibraryAccessibilityID.pickerField) {
        Image(systemName: "magnifyingglass").accessibilityHidden(true)
      } trailing: {
        if !model.query.isEmpty {
          Button {
            model.query = ""
          } label: {
            Label(title: { Text("Clear Search", tableName: "Workspace") }, icon: { Image(systemName: "xmark.circle.fill") }).labelStyle(.iconOnly)
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier(LibraryAccessibilityID.pickerClear)
        }
      }
      .onAppear { isFocused = true }
  }

  private func row(_ line: PickerPlace) -> some View {
    let isSelected = line.container == selection
    return HStack(spacing: Spacing.space1) {
      if model.found == nil {
        Color.clear.frame(width: OutlineRow.indent(line.depth), height: 1)
        chevron(line)
      }
      Button {
        selection = line.container
        onPick()
      } label: {
        HStack(spacing: Spacing.space2) {
          icon(line)
          VStack(alignment: .leading, spacing: 0) {
            title(line).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
            if let path = line.path { Text(verbatim: path).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).truncationMode(.middle) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          if isSelected { Image(systemName: "checkmark").foregroundStyle(ShadowColor.accentText).accessibilityHidden(true) }
        }
        .frame(minHeight: OutlineRow.isTouch ? ShadowMetrics.rowTouch : ShadowMetrics.rowMac)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(isSelected ? .isSelected : [])
      .accessibilityIdentifier(LibraryAccessibilityID.pickerRow(line.container))
    }
    .padding(.trailing, Spacing.space2)
    .background(isSelected ? ShadowColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
  }

  @ViewBuilder
  private func chevron(_ line: PickerPlace) -> some View {
    let side = OutlineRow.isTouch ? ShadowMetrics.controlTouchSm : Spacing.space5
    if let page = line.page, line.hasChildren {
      Button {
        withAnimation(.shadow(.fast)) { model.setOpen(!line.isOpen, page.id) }
      } label: {
        Label {
          line.isOpen ? Text("Hide Subpages", tableName: "Workspace") : Text("Show Subpages", tableName: "Workspace")
        } icon: {
          Image(systemName: "chevron.forward")
            .shadowFont(.caption)
            .foregroundStyle(ShadowColor.textSecondary)
            .rotationEffect(.degrees(line.isOpen ? (direction == .rightToLeft ? -90 : 90) : 0))
        }
        .labelStyle(.iconOnly)
        .frame(width: side, height: OutlineRow.isTouch ? ShadowMetrics.rowTouch : side)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(LibraryAccessibilityID.pickerExpand(page.id))
    } else {
      Color.clear.frame(width: side, height: 1)
    }
  }

  @ViewBuilder
  private func icon(_ line: PickerPlace) -> some View {
    if let page = line.page {
      PageIconView(icon: page.icon, variant: page.variant.known ?? .page, side: Spacing.space5)
    } else {
      Image(systemName: "square.stack").foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space5).accessibilityHidden(true)
    }
  }

  private func title(_ line: PickerPlace) -> Text {
    guard let page = line.page else { return Text(verbatim: PageWords.workspace) }
    guard !page.title.isEmpty else { return Text(verbatim: PageWords.untitled) }
    return Text(MatchedText.attributed(page.title, matches: line.matches))
  }

  private func move(by step: Int, in lines: [PickerPlace]) -> KeyPress.Result {
    guard !lines.isEmpty else { return .ignored }
    let index = lines.firstIndex { $0.container == selection }
    let next = index.map { min(max($0 + step, 0), lines.count - 1) } ?? 0
    selection = lines[next].container
    return .handled
  }

  private static let minimumHeight: CGFloat = 160
  private static let idealHeight: CGFloat = 280
}

/// A title with the letters that were typed set off from the others.
nonisolated enum MatchedText {
  static func attributed(_ title: String, matches: [Range<Int>]) -> AttributedString {
    var result = AttributedString(title)
    for match in matches {
      let units = title.utf16
      guard match.lowerBound >= 0, match.upperBound <= units.count, !match.isEmpty else { continue }
      let start = units.index(units.startIndex, offsetBy: match.lowerBound)
      let end = units.index(units.startIndex, offsetBy: match.upperBound)
      guard let lower = AttributedString.Index(start, within: result), let upper = AttributedString.Index(end, within: result) else { continue }
      result[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
      result[lower..<upper].foregroundColor = ShadowColor.accentText
    }
    return result
  }
}
