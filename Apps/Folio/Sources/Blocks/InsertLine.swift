import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A quiet plus below the last block, or in a column that has none, which is also a place to drop on.
struct InsertLine: View {
  enum Place: Hashable {
    case end
    case column(BlockID)
  }

  let context: BlockContext
  let column: BlockColumn
  let place: Place
  @State private var isTargeted = false

  var body: some View {
    HStack(spacing: 0) {
      InsertMenu(context: context, identifier: identifier, anchor: anchor) {
        Image(systemName: "plus").foregroundStyle(ShadowColor.textTertiary).frame(minWidth: side, minHeight: side, alignment: .leading).contentShape(Rectangle())
      }
      Spacer(minLength: 0)
    }
    .overlay(alignment: .top) { if isTargeted { Capsule().fill(ShadowColor.accent).frame(height: 2) } }
    .frame(maxWidth: column.maxWidth)
    .padding(.leading, column.margin)
    .padding(.trailing, column.trailing)
    .frame(maxWidth: .infinity)
    #if os(macOS)
      // SwiftUI may hand over a file from Finder without its name, or as its address alone. The pasteboard has the file.
      .overlay { if context.isEditable { DropCatcher(place: drop, takesWords: true) } }
    #else
      .onDrop(of: BlockDropTypes.all, delegate: PageDropDelegate(place: drop, size: .zero, isMirrored: false))
    #endif
  }

  private var drop: EndDrop { EndDrop(context: context, place: place, isTargeted: $isTargeted) }

  private var side: CGFloat { ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac }

  private var identifier: String {
    switch place {
    case .end: BlocksAccessibilityID.insertAtEnd
    case .column(let id): BlocksAccessibilityID.part(.insert, id)
    }
  }

  private var anchor: InsertCommand.Anchor {
    switch place {
    case .end: .end
    case .column(let id): .inside(id)
    }
  }
}

/// The insert button of the gutter and of the end of the page: every block there is, by kind.
struct InsertMenu<Label: View>: View {
  let context: BlockContext
  let identifier: String
  let anchor: InsertCommand.Anchor
  @ViewBuilder let label: Label

  var body: some View {
    Menu {
      Group {
        ForEach(InsertCommand.groups(isTemplate: context.surface.template != nil), id: \.group) { group in
          Section(BlockNames.title(of: group.group)) {
            ForEach(group.commands) { command in
              Button {
                InsertCommand.run(command, in: context, at: anchor)
              } label: {
                SwiftUI.Label(BlockNames.title(of: command), systemImage: BlockNames.systemImage(of: command))
              }
              .accessibilityIdentifier(BlocksAccessibilityID.insert(command.id))
            }
          }
        }
        if context.surface.template == nil {
          Section {
            Button {
              InsertCommand.runTemplate(in: context, at: anchor)
            } label: {
              SwiftUI.Label(String(localized: "From Template…", table: "Blocks"), systemImage: "doc.on.doc")
            }
            .accessibilityIdentifier(BlocksAccessibilityID.insert("template"))
          }
        }
      }
      .shadowMenuContent()
    } label: {
      label
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .help(Text("Add a block", tableName: "Blocks"))
    .accessibilityLabel(Text("Add a block", tableName: "Blocks"))
    .accessibilityIdentifier(identifier)
  }
}

/// Carries out a command of an insert menu at a block, without a caret being there first.
@MainActor
enum InsertCommand {
  enum Anchor: Hashable {
    case block(BlockID)
    /// In a column without blocks.
    case inside(BlockID)
    case end
  }

  struct Group {
    let group: SlashCommand.Group
    let commands: [SlashCommand]
  }

  static func groups(isTemplate: Bool) -> [Group] {
    [.text, .media, .layout, .pages].map { group in
      Group(group: group, commands: SlashCommand.all.filter { $0.group == group && (isTemplate || $0.action != .ask(.condition)) })
    }
  }

  /// The blocks of a template, chosen in a sheet, go after the block.
  static func runTemplate(in context: BlockContext, at anchor: Anchor) {
    if let block = block(at: anchor, in: context) { context.model.select(.blocks([block]), in: context.view) }
    context.model.request = .template
  }

  private static func block(at anchor: Anchor, in context: BlockContext) -> BlockID? {
    let model = context.model
    model.activate(context.view)
    switch anchor {
    case .block(let id): return id
    case .end: return model.editor.tree.roots.last
    case .inside(let column):
      // An empty line is made first, and the command turns it into what was chosen.
      model.perform { $0.insert([BlockBranch(Block())], at: BlockPosition(parent: column, index: 0)) }
      return model.editor.tree.children(of: column).first
    }
  }

  static func run(_ command: SlashCommand, in context: BlockContext, at anchor: Anchor) {
    let model = context.model
    let block = block(at: anchor, in: context)
    switch command.action {
    case .insert(let type, let isToggleable), .turnInto(let type, let isToggleable):
      var new = Block(type)
      if isToggleable { new.attributes.isToggleable = true }
      let branch = BlockBranch(new)
      model.perform(caret: .enters) { $0.insertBlock(branch, at: block) }
    case .table: model.perform { $0.insertTable(at: block) }
    case .columns(let count): model.perform { $0.insertColumns(count, at: block) }
    case .ask(let need):
      if let block { model.select(.blocks([block]), in: context.view) }
      model.request = .need(need)
    }
  }
}
