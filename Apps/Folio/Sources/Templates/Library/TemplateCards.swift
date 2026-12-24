import CoreTransferable
import FolioCore
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// A template on its way to another place in its list, within this app only.
nonisolated struct TemplateDragItem: Codable, Transferable {
  let template: TemplateID

  static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .json).visibility(.ownProcess) }
}

/// Cards side by side, as many as fit, and one under the other at the sizes that need the width for words.
struct TemplateGrid<Content: View>: View {
  @ViewBuilder let content: Content
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let column = GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 280 : 160, maximum: 320), spacing: Spacing.space4, alignment: .top)
    LazyVGrid(columns: [column], alignment: .leading, spacing: Spacing.space4) { content }
  }
}

struct TemplateSectionTitle: View {
  let title: Text

  var body: some View {
    title.shadowFont(.title3).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
  }
}

/// One kind of the owner's templates, in the order they gave them.
struct TemplateCards: View {
  let group: TemplateGroup
  let model: TemplatesModel

  private var usual: TemplateID? { if case .rows(_, let usual) = group.kind { usual } else { nil } }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      TemplateSectionTitle(title: group.title)
      TemplateGrid {
        ForEach(group.templates) { template in TemplateCard(template: template, order: group.order, isUsual: template.id == usual, model: model) }
      }
    }
  }
}

private struct TemplateCard: View {
  let template: TemplateSummary
  let order: [TemplateID]
  let isUsual: Bool
  let model: TemplatesModel
  @State private var sketch: TemplateSketch?
  @State private var isTargeted = false

  var body: some View {
    Button(action: open) {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        TemplateThumbnail(sketch: sketch ?? model.sketches[template.root]).frame(height: TemplateCardMetrics.pictureHeight)
        TemplateCardWords(icon: template.icon, variant: template.variant, name: TemplateWords.name(template.name), summary: template.summary)
        if !notes.isEmpty { ShadowFlowLayout(spacing: Spacing.space1) { ForEach(notes, id: \.self) { note in ShadowBadge(Text(verbatim: note)) } } }
      }
    }
    .buttonStyle(.shadowCard)
    .overlay { if isTargeted { RoundedRectangle(cornerRadius: ShadowCardMetrics().cornerRadius, style: .continuous).strokeBorder(ShadowColor.accent, lineWidth: 2) } }
    .contextMenu { menu }
    .draggable(TemplateDragItem(template: template.id))
    .dropDestination(for: TemplateDragItem.self) { items, _ in
      items.first.map { model.move($0.template, onto: template.id, in: order) } ?? false
    } isTargeted: {
      isTargeted = $0
    }
    .task(id: template.root) { sketch = await model.sketches.load(template.root) }
    .accessibilityLabel(Text(verbatim: TemplateWords.name(template.name)))
    .accessibilityValue(Text(verbatim: ([template.summary] + notes).filter { !$0.isEmpty }.joined(separator: ", ")))
    .accessibilityActions { actions }
    .accessibilityIdentifier(TemplatesAccessibilityID.card(template.id))
  }

  private var notes: [String] {
    var notes = [String]()
    if template.variant == nil { notes.append(String(localized: "Needs a newer version", table: "Templates")) }
    if isUsual { notes.append(String(localized: "Default for new rows", table: "Templates")) }
    if let rule = template.recurrence { notes.append(TemplateWords.repeats(rule)) }
    return notes
  }

  private var canUse: Bool { template.variant == .page || template.variant == .database }

  private func open() { model.window.navigator.push(.template(template.id)) }

  @ViewBuilder
  private var menu: some View {
    if canUse { useButton.accessibilityIdentifier(TemplatesAccessibilityID.cardUse) }
    Button(action: open) { Label(title: { Text("Edit Template", tableName: "Templates") }, icon: { Image(systemName: "pencil") }) }
      .accessibilityIdentifier(TemplatesAccessibilityID.cardEdit)
    if template.variant != nil { duplicateButton.accessibilityIdentifier(TemplatesAccessibilityID.cardDuplicate) }
    Divider()
    moveButton(.up).accessibilityIdentifier(TemplatesAccessibilityID.cardEarlier)
    moveButton(.down).accessibilityIdentifier(TemplatesAccessibilityID.cardLater)
    Divider()
    deleteButton.accessibilityIdentifier(TemplatesAccessibilityID.cardDelete)
  }

  @ViewBuilder
  private var actions: some View {
    if canUse { useButton }
    if template.variant != nil { duplicateButton }
    if ListOrder.canMove(template.id, .up, in: order) { moveButton(.up) }
    if ListOrder.canMove(template.id, .down, in: order) { moveButton(.down) }
    deleteButton
  }

  private var useButton: some View {
    Button {
      model.use(template)
    } label: {
      Label(title: { Text("Use Template…", tableName: "Templates") }, icon: { Image(systemName: "plus.square.on.square") })
    }
  }

  private var duplicateButton: some View {
    Button {
      model.duplicate(template)
    } label: {
      Label(title: { Text("Duplicate", tableName: "Templates") }, icon: { Image(systemName: "plus.square.on.square") })
    }
  }

  private func moveButton(_ step: ListOrder.Step) -> some View {
    Button {
      model.move(template.id, step, in: order)
    } label: {
      Label {
        step == .up ? Text("Move Earlier", tableName: "Templates") : Text("Move Later", tableName: "Templates")
      } icon: {
        Image(systemName: step == .up ? "arrow.backward" : "arrow.forward")
      }
    }
    .disabled(!ListOrder.canMove(template.id, step, in: order))
  }

  private var deleteButton: some View {
    Button(role: .destructive) {
      model.delete(template)
    } label: {
      Label(title: { Text("Delete", tableName: "Templates") }, icon: { Image(systemName: "trash") })
    }
  }
}

enum TemplateCardMetrics {
  static let pictureHeight: CGFloat = 132
}

/// The words under a card's picture, with room for two lines each time so that cards beside each other line up.
struct TemplateCardWords: View {
  let icon: PageIcon?
  let variant: TemplateVariant?
  let name: String
  let summary: String
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      HStack(spacing: Spacing.space2) {
        PageIconView(icon: icon, variant: variant?.pageVariant ?? .page)
        Text(verbatim: name).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
      }
      Text(verbatim: summary)
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 6 : 2, reservesSpace: !dynamicTypeSize.isAccessibilitySize)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The built-in templates, by what they are for.
struct GalleryCards: View {
  let templates: [GalleryTemplate]
  let model: TemplatesModel
  let onPreview: (GalleryTemplate) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        TemplateSectionTitle(title: Text("Built in", tableName: "Templates"))
        Text("Add one to change it and use it as your own.", tableName: "Templates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
      ForEach(GalleryGroup.allCases, id: \.self) { group in
        let shown = templates.filter { $0.group == group }
        if !shown.isEmpty {
          VStack(alignment: .leading, spacing: Spacing.space3) {
            Text(verbatim: group.title).shadowFont(.headline).foregroundStyle(ShadowColor.textSecondary).accessibilityAddTraits(.isHeader)
            TemplateGrid { ForEach(shown) { template in GalleryCard(template: template, model: model) { onPreview(template) } } }
          }
        }
      }
    }
  }
}

private struct GalleryCard: View {
  let template: GalleryTemplate
  let model: TemplatesModel
  let onPreview: () -> Void
  @State private var sketch: TemplateSketch?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      Button(action: onPreview) {
        VStack(alignment: .leading, spacing: Spacing.space3) {
          TemplateThumbnail(sketch: sketch ?? model.sketches[template]).frame(height: TemplateCardMetrics.pictureHeight)
          TemplateCardWords(icon: template.icon, variant: template.variant, name: template.name, summary: template.summary)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(verbatim: template.name))
      .accessibilityValue(Text(verbatim: template.summary))
      .accessibilityHint(Text("Shows a preview", tableName: "Templates"))
      .accessibilityIdentifier(TemplatesAccessibilityID.gallery(template))
      Button {
        model.add(template)
      } label: {
        Text("Add", tableName: "Templates").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowBordered)
      .accessibilityLabel(Text("Add \(template.name)", tableName: "Templates"))
      .accessibilityIdentifier(TemplatesAccessibilityID.galleryAdd(template))
    }
    .shadowCard()
    .task(id: template) { sketch = await model.sketches.load(template) }
  }
}

/// What repeating templates made last and make next.
struct RepeatingTemplates: View {
  let items: [RecurringPages.Item]
  let today: CivilDate
  @Environment(FolioNavigator.self) private var navigator

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      TemplateSectionTitle(title: Text("Made for you", tableName: "Templates"))
      VStack(spacing: 0) {
        ForEach(items) { item in
          if item.id != items.first?.id { Divider() }
          row(item)
        }
      }
      .shadowCard()
    }
  }

  private func row(_ item: RecurringPages.Item) -> some View {
    Button {
      navigator.push(item.page.map { .page($0.id) } ?? .template(item.id))
    } label: {
      HStack(spacing: Spacing.space3) {
        PageIconView(icon: item.page?.icon ?? item.template.icon, variant: item.template.variant?.pageVariant ?? .page, side: Spacing.space6)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: item.page.map { TemplateWords.pageTitle($0.title) } ?? TemplateWords.name(item.template.name)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: RepeatingWords.line(item, today: today)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .padding(.vertical, Spacing.space2)
      .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(TemplatesAccessibilityID.repeating(item.id))
  }
}

nonisolated enum RepeatingWords {
  static func line(_ item: RecurringPages.Item, today: CivilDate) -> String {
    let made = item.day.flatMap { day in item.page.map { _ in made(from: item.template.name, on: day, today: today) } }
    let next = next(item.next, rule: item.template.recurrence, today: today)
    return [made, next].compactMap(\.self).joined(separator: " · ")
  }

  static func made(from name: String, on day: CivilDate, today: CivilDate) -> String {
    let name = TemplateWords.name(name)
    if day == today { return String(localized: "Made from \(name) today", table: "Templates") }
    return String(localized: "Made from \(name) on \(TemplateWords.day(day, from: today))", table: "Templates")
  }

  static func next(_ day: CivilDate?, rule: RecurrenceRule?, today: CivilDate) -> String {
    if rule?.isPaused == true { return String(localized: "Paused", table: "Templates") }
    guard let day else { return String(localized: "Ended", table: "Templates") }
    return String(localized: "Next on \(TemplateWords.day(day, from: today))", table: "Templates")
  }
}
