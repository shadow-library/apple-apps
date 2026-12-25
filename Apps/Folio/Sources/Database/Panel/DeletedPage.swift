import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Properties, options and views that can be brought back, whichever device deleted them.
struct DeletedPage: View {
  let model: DatabaseModel
  @State private var list = ReadObserver<[DeletedDatabaseParts.Item]>()
  @State private var attempt = 0

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .task(id: attempt) {
        let (workspace, database) = (model.services.workspace, model.database)
        await list.run({ workspace.observe(DeletedDatabaseParts.kinds) { try DeletedDatabaseParts.load(of: database, in: $0)?.items ?? [] } })
      }
  }

  @ViewBuilder
  private var content: some View {
    switch list.state {
    case .loading: ShadowLoading(Text("Loading", tableName: "Database"))
    case .failed(let failure):
      ShadowContentUnavailable(
        Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }, identifier: DatabaseAccessibilityID.deletedFailed
      ) {
        Button {
          attempt += 1
        } label: {
          Text("Try Again", tableName: "Database")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(DatabaseAccessibilityID.deletedTryAgain)
      }
    case .loaded(let items) where items.isEmpty:
      ShadowContentUnavailable(
        Text("Nothing deleted", tableName: "Database"), systemImage: "trash",
        message: Text("Properties, options and views you delete can be brought back from here.", tableName: "Database"), identifier: DatabaseAccessibilityID.deletedEmpty)
    case .loaded(let items): rows(items)
    }
  }

  private func rows(_ items: [DeletedDatabaseParts.Item]) -> some View {
    Form {
      Section {
        ForEach(items) { item in row(item, DeletedPartWords(item)) }
      } footer: {
        PanelNote(Text("They stay here until the database itself is deleted for good.", tableName: "Database"))
      }
    }
    .panelForm()
  }

  private func row(_ item: DeletedDatabaseParts.Item, _ words: DeletedPartWords) -> some View {
    HStack(spacing: Spacing.space3) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
        DeletedPartIcon(part: item.part).frame(width: Spacing.space5)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: words.name).foregroundStyle(ShadowColor.textPrimary).lineLimit(2)
          VStack(alignment: .leading, spacing: 0) { ForEach(words.lines, id: \.self) { Text(verbatim: $0).fixedSize(horizontal: false, vertical: true) } }
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      Button {
        model.restore(item)
      } label: {
        Text("Restore", tableName: "Database")
      }
      .buttonStyle(.shadowBordered)
      .disabled(model.isLocked || item.otherSide?.isLocked == true)
      .accessibilityLabel(Text("Restore \(words.name)", tableName: "Database"))
      .accessibilityIdentifier(DatabaseAccessibilityID.deletedRestore(words.key))
    }
  }
}

private struct DeletedPartIcon: View {
  let part: DeletedDatabaseParts.Part

  var body: some View {
    switch part {
    case .property(let property): symbol(property.type.known.map(DatabaseWords.symbol) ?? NewerVersion.symbol)
    case .option(let option, _): Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(FolioPalette.hue(option.color)).accessibilityHidden(true)
    case .view(let view): ViewIcon(view: view).foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private func symbol(_ name: String) -> some View {
    Image(systemName: name).imageScale(.small).foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
  }
}

/// What the list says of one deleted part.
nonisolated struct DeletedPartWords: Equatable {
  /// Tells its row apart from the others.
  let key: String
  let name: String
  /// What it was, when it was deleted and how much it holds, and what comes back with it.
  let lines: [String]

  init(_ item: DeletedDatabaseParts.Item, locale: Locale = .autoupdatingCurrent) {
    name = Self.name(of: item.part)
    let kind: String
    switch item.part {
    case .property(let property):
      key = RowKey.make(property.id.uuid)
      kind = String(localized: "Property · \(Self.type(of: property))", table: "Database")
    case .option(let option, let property):
      key = RowKey.make(option.id.uuid)
      kind = String(localized: "Option of “\(Self.name(of: .property(property)))”", table: "Database")
    case .view(let view):
      key = RowKey.make(view.id.uuid)
      kind = String(localized: "View · \(String(localized: DatabaseWords.name(of: view.layout)))", table: "Database")
    }
    let deleted = item.deletedAt.map { day in
      String(localized: "Deleted \(day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)))", table: "Database")
    }
    lines = [kind, deleted, item.rows.map(Self.rows), item.otherSide.map { Self.other($0, isHere: item.part.database == $0.property.database) }].compactMap(\.self)
  }

  static func name(of part: DeletedDatabaseParts.Part) -> String {
    if case .view(let view) = part { return DatabaseWords.name(of: view) }
    return part.name.isEmpty ? String(localized: "Untitled", table: "Database") : part.name
  }

  private static func type(of property: PropertyRecord) -> String { String(localized: property.type.known.map(DatabaseWords.name) ?? NewerVersion.name) }

  private static func rows(_ count: Int) -> String {
    count == 0 ? String(localized: "Not used in any row", table: "Database") : String(localized: "Used in \(count) rows", table: "Database")
  }

  private static func other(_ side: DeletedDatabaseParts.OtherSide, isHere: Bool) -> String {
    let (name, database) = (name(of: .property(side.property)), DatabaseWords.title(of: side.database))
    if isHere { return String(localized: "Its other side “\(name)” comes back too.", table: "Database") }
    if side.isLocked { return String(localized: "Its other side “\(name)” in “\(database)” comes back too. Unlock “\(database)” first.", table: "Database") }
    return String(localized: "Its other side “\(name)” in “\(database)” comes back too.", table: "Database")
  }
}

nonisolated extension DeletedDatabaseParts.Part {
  fileprivate var database: PageID {
    switch self {
    case .property(let property), .option(_, let property): property.database
    case .view(let view): view.database
    }
  }
}
