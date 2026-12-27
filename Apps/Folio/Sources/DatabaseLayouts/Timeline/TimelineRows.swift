import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A row with a line of its own: its title, which stays at the leading edge, and its bar among the days.
struct TimelineRowLine: View {
  let line: TimelineLine
  let place: RowPlace
  let row: DatabaseRow
  let data: TimelineData
  let geometry: TimelineGeometry
  let model: DatabaseModel
  let state: TimelineState
  let snapshot: DatabaseSnapshot
  let height: CGFloat
  @State private var isHovering = false
  @Environment(\.layoutDirection) private var direction

  private var dated: DatedRow? { data.dates[row.id] }
  private var isEditing: Bool { model.editing == CellPlace(row: row.id, field: .title, group: place.group) }
  private var isSelected: Bool { model.selection.contains(row.id) }

  var body: some View {
    ZStack(alignment: .topLeading) {
      if dated == nil {
        UndatedTrack(row: row, geometry: geometry, title: titleWidth, model: model, snapshot: snapshot, height: height)
      } else {
        TimelineTrack(bars: line.bars, group: place.group, data: data, geometry: geometry, model: model, state: state, snapshot: snapshot, showsTitles: false, height: height)
      }
      title.pinnedToLeadingEdge(direction)
      if let dated { TimelineJump(dated: dated, state: state, geometry: geometry, height: height) { state.show(dated, data, direction) } }
    }
    .frame(width: geometry.width, height: height, alignment: .topLeading)
    .background(isSelected || state.cursor == place ? ShadowColor.selectionRow : isHovering ? ShadowColor.bgHover : .clear)
    .overlay(alignment: .bottom) { ShadowColor.borderSubtle.frame(height: 1) }
    .onHover { isHovering = $0 }
  }

  /// A row without a date has nowhere else to say its title, so it has it even where the others carry theirs on their bars.
  private var titleWidth: CGFloat { data.sharesLanes ? min(200, geometry.viewport * 0.5) : geometry.title }

  @ViewBuilder
  private var title: some View {
    let fields = snapshot.cardFields(of: row).filter { $0.key != snapshot.dateField }
    HStack(spacing: Spacing.space1) {
      if isEditing {
        LayoutTitleEditor(row: row, model: model, snapshot: snapshot)
      } else {
        if isSelected { SelectionMark(isSelected: true) }
        LayoutRowTitle(row: row, style: .subheadline)
        Spacer(minLength: 0)
      }
    }
    .padding(.horizontal, Spacing.space2)
    .frame(width: titleWidth, height: height, alignment: .leading)
    .background(isSelected || state.cursor == place ? ShadowColor.selectionRow : isHovering ? ShadowColor.bgHover : .clear)
    .background(ShadowColor.surfaceApp)
    .overlay(alignment: .trailing) { ShadowColor.borderDefault.frame(width: 1) }
    .contentShape(Rectangle())
    .onTapGesture { if !isEditing { LayoutActions(model).tap(row.id, extending: PointerModifiers.isExtending) } }
    .modifier(LayoutRowDrag(row: row, group: place.group, model: model))
    .contextMenu { TimelineRowMenu(place: place, dated: dated, data: data, model: model, state: state, direction: direction).shadowMenuContent() }
    .help(Text(verbatim: LayoutWords.title(of: row)))
    .accessibilityElement(children: isEditing ? .contain : .ignore)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: row)))
    .accessibilityValue(Text(verbatim: TimelineSpeech.text(row, dated, fields, snapshot)))
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { model.open(row.id) }
    .modifier(RowDateActions(row: row.id, dated: dated, model: model, snapshot: snapshot))
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineRow(row.id))
  }
}

enum TimelineSpeech {
  static func text(_ row: DatabaseRow, _ dated: DatedRow?, _ fields: [DatabaseField], _ snapshot: DatabaseSnapshot) -> String {
    let days = dated.map(RowDays.text) ?? String(localized: "No Date", table: "DatabaseLayouts")
    return [days, RowSpeech.text(row, fields, ValueText(shown: snapshot.lookup))].filter { !$0.isEmpty }.joined(separator: ", ")
  }
}

/// What a bar's menu has beyond that of any row.
struct TimelineRowMenu: View {
  let place: RowPlace
  let dated: DatedRow?
  let data: TimelineData
  let model: DatabaseModel
  let state: TimelineState
  let direction: LayoutDirection

  var body: some View {
    if let dated {
      Button {
        state.show(dated, data, direction)
      } label: {
        Label(title: { Text("Show Dates", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "scope") })
      }
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineMenuShow)
      if ShadowDensity.current == .touch, let snapshot = model.snapshot, LayoutActions.canChangeDates(snapshot) {
        Button {
          state.show(dated, data, direction)
          state.adjusted = dated.id
        } label: {
          Label(title: { Text("Adjust Dates", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "arrow.left.and.right") })
        }
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineMenuAdjust)
      }
      Divider()
    }
    LayoutRowMenu(row: place.row, group: place.group, model: model)
  }
}

/// Leads to a bar that is out of sight, on the side it lies. It watches the scrolling by itself, so that the row need not.
private struct TimelineJump: View {
  let dated: DatedRow
  let state: TimelineState
  let geometry: TimelineGeometry
  let height: CGFloat
  let show: () -> Void
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let isBefore = dated.last.dayNumber < state.visible.lowerBound
    HStack(spacing: 0) {
      if isBefore { button("chevron.backward") }
      Spacer(minLength: 0)
      if dated.first.dayNumber > state.visible.upperBound { button("chevron.forward") }
    }
    .padding(.leading, geometry.title)
    .frame(width: geometry.viewport, height: height)
    .pinnedToLeadingEdge(direction)
    .accessibilityHidden(true)
  }

  private func button(_ symbol: String) -> some View {
    Button(action: show) {
      Image(systemName: symbol)
        .imageScale(.small)
        .foregroundStyle(ShadowColor.textSecondary)
        .frame(width: 24, height: 24)
        .background(ShadowColor.surfaceRaised, in: Circle())
        .overlay { Circle().strokeBorder(ShadowColor.borderSubtle, lineWidth: 1) }
        .frame(width: max(IconButton.side, 32), height: height)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(Text(verbatim: RowDays.text(dated)))
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineJump(dated.id))
  }
}

/// The days of a row without a date. A click on one gives it that day.
private struct UndatedTrack: View {
  let row: DatabaseRow
  let geometry: TimelineGeometry
  let title: CGFloat
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let height: CGFloat
  @State private var day: CivilDate?
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    if LayoutActions.canChangeDates(snapshot) {
      Color.clear
        .frame(width: geometry.width, height: height)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { point in
          if let day = day(at: point) { LayoutActions(model).move([RowMove(row: row.id, day: day)], snapshot) }
        }
        .onContinuousHover(coordinateSpace: .local) { phase in
          switch phase {
          case .active(let point):
            let hovered = day(at: point)
            if hovered != day { day = hovered }
          case .ended: day = nil
          }
        }
        .overlay(alignment: .topLeading) { ghost }
        .overlay(alignment: .topLeading) {
          Text("No Date", tableName: "DatabaseLayouts")
            .shadowFont(.caption)
            .foregroundStyle(ShadowColor.textTertiary)
            .padding(.leading, title + Spacing.space3)
            .frame(height: height)
            .opacity(day == nil ? 1 : 0)
            .pinnedToLeadingEdge(direction)
            .allowsHitTesting(false)
        }
        .help(Text("Choose a day for this row", tableName: "DatabaseLayouts"))
        .accessibilityHidden(true)
    }
  }

  @ViewBuilder
  private var ghost: some View {
    if let day, let span = geometry.span(day...day) {
      RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
        .strokeBorder(ShadowColor.accent, lineWidth: 1.5)
        .frame(width: max(span.width, 8), height: height - 8)
        .overlay(alignment: .leading) {
          Text(verbatim: DateText.day(day)).shadowFont(.caption).foregroundStyle(ShadowColor.accentText).fixedSize().padding(.leading, max(span.width, 8) + Spacing.space1)
        }
        .placed(x: span.x, y: 4)
        .allowsHitTesting(false)
    }
  }

  private func day(at point: CGPoint) -> CivilDate? { geometry.date(at: ReadingAxis(isReversed: direction == .rightToLeft).leading(point.x, in: geometry.width)) }
}

/// The bars of one line.
struct TimelineTrack: View {
  let bars: [TimelineLayout.Bar]
  let group: RowGroup.Key?
  let data: TimelineData
  let geometry: TimelineGeometry
  let model: DatabaseModel
  let state: TimelineState
  let snapshot: DatabaseSnapshot
  /// Whether the bars are all there is of their rows, so that they also speak for them.
  let showsTitles: Bool
  let height: CGFloat

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear.frame(width: geometry.width, height: height)
      ForEach(bars) { bar in
        if let row = data.rows[bar.row], let dated = data.dates[bar.row] {
          TimelineBarView(
            row: row, dated: dated, group: group, color: data.colors[bar.row], data: data, geometry: geometry, model: model, state: state, snapshot: snapshot, speaks: showsTitles,
            height: height)
        }
      }
    }
    .overlay(alignment: .bottom) { if showsTitles { ShadowColor.borderSubtle.frame(height: 1) } }
    .accessibilityElement(children: .contain)
    .accessibilityHidden(!showsTitles)
  }
}

/// A row over its days. The pointer moves it by its middle and changes its first or last day by an end; by touch it is held to drag it, or pulled once its dates are
/// being adjusted.
private struct TimelineBarView: View {
  let row: DatabaseRow
  let dated: DatedRow
  let group: RowGroup.Key?
  let color: FolioColor?
  let data: TimelineData
  let geometry: TimelineGeometry
  let model: DatabaseModel
  let state: TimelineState
  let snapshot: DatabaseSnapshot
  let speaks: Bool
  let height: CGFloat
  @State private var isHovering = false
  @GestureState private var isPulling = false
  @Environment(\.layoutDirection) private var direction

  private var isTouch: Bool { ShadowDensity.current == .touch }
  private var isEditing: Bool { speaks && model.editing == CellPlace(row: row.id, field: .title, group: group) }
  private var isSelected: Bool { model.selection.contains(row.id) }
  private var isAdjusted: Bool { state.adjusted == row.id }
  private var canPull: Bool { LayoutActions.canChangeDates(snapshot) && !isEditing && (!isTouch || isAdjusted) }

  var body: some View {
    let days = state.pull?.days(of: row.id) ?? dated.first...dated.last
    if let span = geometry.span(days) {
      let width = max(span.width - 2, 6)
      Group {
        if isEditing {
          LayoutTitleEditor(row: row, model: model, snapshot: snapshot)
            .padding(.horizontal, Spacing.space2)
            .frame(width: max(width, 180), height: height - 8)
            .background(ShadowColor.surfaceCard, in: shape(days))
            .overlay { shape(days).strokeBorder(ShadowColor.accent, lineWidth: 2) }
        } else {
          bar(days, width: width)
        }
      }
      .placed(x: span.x + 1, y: 4)
      .zIndex(isPulling || isEditing || isAdjusted ? 1 : 0)
    }
  }

  private func bar(_ days: ClosedRange<CivilDate>, width: CGFloat) -> some View {
    content(width: width)
      .frame(width: width, height: height - 8, alignment: .leading)
      .background(color.map { FolioPalette.tint($0) } ?? ShadowColor.accentSoft, in: shape(days))
      .overlay {
        let isMarked = isSelected || isAdjusted || state.pull?.days(of: row.id) != nil
        shape(days).strokeBorder(isMarked ? ShadowColor.accent : isHovering ? ShadowColor.borderStrong : ShadowColor.borderSubtle, lineWidth: isMarked ? 2 : 1)
      }
      .contentShape(Rectangle())
      .onTapGesture { if !isAdjusted { LayoutActions(model).tap(row.id, extending: PointerModifiers.isExtending) } }
      .modifier(TimelineGrip(isPulled: canPull, row: row, group: group, model: model, gesture: pulling(.whole)))
      .overlay { if canPull { ends(days, width: width) } }
      .onHover { isHovering = $0 }
      .contextMenu { TimelineRowMenu(place: RowPlace(row: row.id, group: group), dated: dated, data: data, model: model, state: state, direction: direction).shadowMenuContent() }
      .help(Text(verbatim: "\(LayoutWords.title(of: row)) · \(RowDays.text(dated))"))
      .onChange(of: isPulling) { if !isPulling { state.cancelPull() } }
      .modifier(TimelineBarSpeech(isSpoken: speaks, row: row, dated: dated, isSelected: isSelected, model: model, snapshot: snapshot))
  }

  private func shape(_ days: ClosedRange<CivilDate>) -> UnevenRoundedRectangle {
    let start = days.lowerBound < data.range.lowerBound ? 0 : Radius.sm
    let end = days.upperBound > data.range.upperBound ? 0 : Radius.sm
    return UnevenRoundedRectangle(topLeadingRadius: start, bottomLeadingRadius: start, bottomTrailingRadius: end, topTrailingRadius: end, style: .continuous)
  }

  /// The title and what the view shows of the row, kept in sight while a long bar is scrolled through.
  @ViewBuilder
  private func content(width: CGFloat) -> some View {
    if width >= 32 {
      let title = geometry.title
      let text = ValueText(shown: snapshot.lookup)
      let line = snapshot.cardFields(of: row).filter { $0.key != snapshot.dateField }.map { text.string(for: row[$0.key], in: $0) }.filter { !$0.isEmpty }.joined(separator: " · ")
      HStack(spacing: Spacing.space2) {
        LayoutRowTitle(row: row, style: .footnote).layoutPriority(1)
        if !line.isEmpty { Text(verbatim: line).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(1) }
      }
      .padding(.horizontal, Spacing.space2)
      .frame(maxWidth: min(width, max(geometry.track, 80)), alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .slides(direction) { hidden, label in TimelineLabel.shift(hidden: hidden > 0 ? hidden + title : 0, label: label, stretch: width) }
      .frame(width: width, alignment: .leading)
      .clipped()
    }
  }

  /// A short bar has its handles outside, so that its middle can still be taken.
  private func ends(_ days: ClosedRange<CivilDate>, width: CGFloat) -> some View {
    let grip: CGFloat = isTouch ? 28 : 8
    let isShort = width < 3 * grip
    return HStack(spacing: 0) {
      if days.lowerBound >= data.range.lowerBound { end(.start, grip) }
      Spacer(minLength: 0)
      if days.upperBound <= data.range.upperBound { end(.end, grip) }
    }
    .padding(.horizontal, isShort ? -grip : 0)
  }

  private func end(_ part: TimelinePull.Part, _ width: CGFloat) -> some View {
    Color.clear
      .frame(width: width)
      .overlay { if isTouch || isHovering { Capsule().fill(ShadowColor.accent).frame(width: 4, height: height / 3) } }
      .contentShape(Rectangle())
      #if os(macOS)
        .pointerStyle(.columnResize)
      #endif
      .onHover { if $0 { isHovering = true } }
      .highPriorityGesture(pulling(part))
      .accessibilityHidden(true)
  }

  private func pulling(_ part: TimelinePull.Part) -> some Gesture {
    DragGesture(minimumDistance: isTouch ? 0 : 3, coordinateSpace: .named(TimelineState.viewport))
      .updating($isPulling) { _, isPulling, _ in isPulling = true }
      .onChanged { value in
        let others = part == .whole ? LayoutActions(model).affected(by: row.id, snapshot).compactMap { data.dates[$0] } : []
        state.pull(part, dated, with: others, from: value.startLocation, to: value.location)
      }
      .onEnded { _ in state.finishPull(model, snapshot) }
  }
}

/// How a bar is moved: pulled along the days, or picked up by the system's own drag where a finger would scroll instead.
private struct TimelineGrip<Pulling: Gesture>: ViewModifier {
  let isPulled: Bool
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel
  let gesture: Pulling

  func body(content: Content) -> some View {
    if isPulled {
      content.highPriorityGesture(gesture)
    } else if ShadowDensity.current == .touch {
      content.modifier(LayoutRowDrag(row: row, group: group, model: model))
    } else {
      content
    }
  }
}

/// A bar that is the only sign of its row is read as one. Beside a title the title says it all.
private struct TimelineBarSpeech: ViewModifier {
  let isSpoken: Bool
  let row: DatabaseRow
  let dated: DatedRow
  let isSelected: Bool
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  func body(content: Content) -> some View {
    if isSpoken {
      content
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: LayoutWords.title(of: row)))
        .accessibilityValue(Text(verbatim: TimelineSpeech.text(row, dated, snapshot.cardFields(of: row).filter { $0.key != snapshot.dateField }, snapshot)))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.open(row.id) }
        .modifier(RowDateActions(row: row.id, dated: dated, model: model, snapshot: snapshot))
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineBar(row.id))
    } else {
      content.accessibilityElement(children: .ignore).accessibilityIdentifier(DatabaseLayoutsAccessibilityID.timelineBar(row.id))
    }
  }
}

/// Where rows share lines, one that lies far away is on none of them. These say how many there are on either side, and lead to the nearest.
struct TimelineOutside: View {
  let data: TimelineData
  let state: TimelineState
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let earlier = data.dates.values.filter { $0.last.dayNumber < state.visible.lowerBound }
    let later = data.dates.values.filter { $0.first.dayNumber > state.visible.upperBound }
    HStack {
      if let nearest = earlier.max(by: { $0.last < $1.last }) {
        button(nearest, "chevron.backward", DatabaseLayoutsAccessibilityID.timelineEarlier) { Text("\(earlier.count) earlier", tableName: "DatabaseLayouts") }
      }
      Spacer(minLength: 0)
      if let nearest = later.min(by: { $0.first < $1.first }) {
        button(nearest, "chevron.forward", DatabaseLayoutsAccessibilityID.timelineLater) { Text("\(later.count) later", tableName: "DatabaseLayouts") }
      }
    }
    .padding(Spacing.space3)
  }

  private func button(_ row: DatedRow, _ symbol: String, _ identifier: String, @ViewBuilder title: () -> Text) -> some View {
    Button {
      state.show(row, data, direction)
    } label: {
      Label(title: title, icon: { Image(systemName: symbol) })
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textPrimary)
        .padding(.horizontal, Spacing.space3)
        .frame(minHeight: IconButton.side)
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .shadowGlass(in: .capsule)
    .accessibilityIdentifier(identifier)
  }
}
