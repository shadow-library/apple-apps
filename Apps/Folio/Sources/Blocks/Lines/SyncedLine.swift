import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The blocks of a reusable block, as they are in every place that shows them. They are edited where they belong.
struct SyncedLine: View {
  let context: BlockContext
  let block: BlockModel
  @State private var isHovered = false

  var body: some View {
    let template = block.block.attributes.template
    // Until the page is saved with a block that was just put in, nobody has looked its content up.
    let isKnown = context.surface.synced != nil && !context.model.saveState.isBusy
    VStack(alignment: .leading, spacing: Spacing.space1) {
      SyncedBody(state: context.surface.synced?.state(of: template), content: context.surface.synced, path: template.map { [$0] } ?? [], layout: context.layout, isKnown: isKnown)
      if case .shown(let source)? = context.surface.synced?.state(of: template) { footer(source) }
    }
    .padding(Spacing.space3)
    .overlay {
      RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(isHovered ? ShadowColor.borderDefault : ShadowColor.borderSubtle)
    }
    .modifier(ObjectSelection(context: context, id: block.id))
    .onHover { isHovered = $0 }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Reusable Block", tableName: "Blocks"))
  }

  private func footer(_ source: SyncedContent.Source) -> some View {
    HStack(spacing: Spacing.space2) {
      Image(systemName: "arrow.triangle.2.circlepath").imageScale(.small).accessibilityHidden(true)
      Text(verbatim: source.name.isEmpty ? String(localized: "Untitled", table: "Blocks") : source.name).lineLimit(1)
      if source.isDeleted { Text("Deleted", tableName: "Blocks").foregroundStyle(ShadowColor.textTertiary) }
      Spacer(minLength: Spacing.space2)
      Button {
        context.surface.open(.page(source.page))
      } label: {
        Text("Edit Original", tableName: "Blocks").foregroundStyle(ShadowColor.accentText).frame(minHeight: IconButton.side).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(BlocksAccessibilityID.part(.edit, block.id))
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
  }
}

/// What a synced block shows, in the page and inside another one.
struct SyncedBody: View {
  let state: SyncedContent.State?
  let content: SyncedContent?
  /// The templates whose blocks it is inside, its own last.
  let path: [TemplateID]
  let layout: PageLayout
  let isKnown: Bool

  var body: some View {
    switch state {
    case .shown(let source): PreviewLines(tree: source.blocks, column: nil, look: PreviewLook(layout: layout, synced: content, path: path))
    case .loop: note(Text("A reusable block can’t show itself.", tableName: "Blocks"), "arrow.triangle.2.circlepath")
    case .gone where isKnown: note(Text("This reusable block is gone, or has not arrived on this device yet.", tableName: "Blocks"), "questionmark.square.dashed")
    case .gone, nil: ShadowLoading(Text("Loading", tableName: "Blocks"), extent: .inline)
    }
  }

  private func note(_ words: Text, _ systemImage: String) -> some View {
    Label {
      words
    } icon: {
      Image(systemName: systemImage)
    }
    .shadowFont(.callout)
    .foregroundStyle(ShadowColor.textSecondary)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The head of a section that a template keeps only for some answers.
struct ConditionLine: View {
  let context: BlockContext
  let block: BlockModel
  let isHollow: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        context.surface.sheet = .condition(block.id)
      } label: {
        ConditionLabel(condition: block.block.attributes.condition, fields: context.surface.template?.form ?? [])
      }
      .buttonStyle(.plain)
      .disabled(!context.isEditable || context.surface.template == nil)
      .accessibilityHint(Text("Changes the condition", tableName: "Blocks"))
      .accessibilityIdentifier(BlocksAccessibilityID.part(.rule, block.id))
      if isHollow, context.isEditable {
        Button {
          context.model.activate(context.view)
          context.model.perform { $0.insert([BlockBranch(Block())], at: BlockPosition(parent: block.id, index: 0)) }
        } label: {
          Text("Nothing inside yet. Add a line.", tableName: "Blocks").shadowFont(.callout).foregroundStyle(ShadowColor.textTertiary)
            .frame(maxWidth: .infinity, minHeight: IconButton.side, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(BlocksAccessibilityID.part(.inside, block.id))
      }
    }
    .padding(.leading, BlockMeasure.barInset)
    .contextMenu { BlockMenuContent(context: context, id: block.id) }
  }
}

struct ConditionLabel: View {
  let condition: TemplateCondition?
  let fields: [FormField]

  var body: some View {
    Label {
      Text(verbatim: ConditionWords.sentence(condition, fields: fields))
    } icon: {
      Image(systemName: "arrow.triangle.branch")
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
    .contentShape(Rectangle())
  }
}

nonisolated enum ConditionWords {
  static func sentence(_ condition: TemplateCondition?, fields: [FormField]) -> String {
    guard let condition else { return String(localized: "Always kept. Add a condition.", table: "Blocks") }
    let label = fields.first { $0.key == condition.key }?.label ?? ""
    let name = label.isEmpty ? condition.key : label
    return switch condition.comparison {
    case .equals: String(localized: "Kept when “\(name)” is “\(condition.value)”", table: "Blocks")
    case .notEquals: String(localized: "Kept when “\(name)” is not “\(condition.value)”", table: "Blocks")
    case .contains: String(localized: "Kept when “\(name)” contains “\(condition.value)”", table: "Blocks")
    case .isAnswered: String(localized: "Kept when “\(name)” is answered", table: "Blocks")
    case .isNotAnswered: String(localized: "Kept when “\(name)” is not answered", table: "Blocks")
    }
  }
}

/// A view of a database among the text, with the way to the database's own page.
struct DatabaseLine: View {
  let context: BlockContext
  let block: BlockModel

  var body: some View {
    if let page = block.block.attributes.page {
      let reference = context.surface.references?[page]
      VStack(alignment: .leading, spacing: Spacing.space1) {
        header(page, reference)
        if reference?.standing.isTrashed == true || reference?.standing == .absent {
          EmptyView()
        } else {
          DatabaseView(database: page, style: .inline(block.block.attributes.view))
        }
      }
      .accessibilityElement(children: .contain)
    } else {
      MissingFile(title: Text("Choose a database", tableName: "Blocks"), systemImage: "tablecells", id: block.id, isEditable: context.isEditable) {
        context.model.select(.blocks([block.id]), in: context.view)
        context.model.request = .need(.database)
      }
    }
  }

  private func header(_ page: PageID, _ reference: PageReference?) -> some View {
    HStack(spacing: Spacing.space2) {
      Button {
        context.surface.open(.page(page))
      } label: {
        PageLinkLabel(reference: reference, isKnown: context.surface.references != nil && !context.model.saveState.isBusy)
      }
      .buttonStyle(.plain)
      .disabled(reference?.standing == .absent)
      .accessibilityHint(Text("Opens the database as a page", tableName: "Blocks"))
      .accessibilityIdentifier(BlocksAccessibilityID.part(.open, block.id))
      if context.isEditable, let views = context.surface.views[page], views.count > 1 {
        Menu {
          ForEach(views) { view in
            ShadowMenuChoice(isSelected: view.id == shownView(views), identifier: BlocksAccessibilityID.menu("view-\(RowKey.make(view.id.uuid))")) {
              context.model.perform { $0.updateAttributes(of: [block.id]) { $0.view = view.id } }
            } title: {
              Text(verbatim: view.name)
            }
          }
        } label: {
          HStack(spacing: Spacing.space1) {
            Text(verbatim: views.first { $0.id == shownView(views) }?.name ?? "").lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true)
          }
          .modifier(QuietControl())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text("View", tableName: "Blocks"))
        .accessibilityIdentifier(BlocksAccessibilityID.part(.database, block.id))
      }
    }
    .contextMenu { BlockMenuContent(context: context, id: block.id) }
  }

  private func shownView(_ views: [BlockSurface.ViewChoice]) -> ViewID? {
    let chosen = block.block.attributes.view
    return views.contains { $0.id == chosen } ? chosen : views.first?.id
  }
}
