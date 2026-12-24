import FolioCore
import ShadowDesignSystem
import SwiftUI

/// What narrows and orders the rows on screen, each part by itself, and how many rows are left.
struct DatabaseChips: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var panel: PanelPage?

  var body: some View {
    let saved = FilterParts.of(model.view?.filter)
    let trial = FilterParts.of(model.query.quickFilter)
    let sorts = model.view?.sorts ?? []
    // Stays while its panel is open, which would close with it when the last condition is taken out.
    if !saved.isEmpty || !trial.isEmpty || !sorts.isEmpty || panel != nil {
      ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space1) {
        ForEach(Array(saved.enumerated()), id: \.offset) { index, node in
          let key = String(index)
          chip(
            sentence(node), symbol: "line.3.horizontal.decrease", opens: .filter, identifier: DatabaseAccessibilityID.chipFilter(key),
            removal: DatabaseAccessibilityID.chipRemoveFilter(key)
          ) {
            model.setFilter(FilterParts.removing(index, from: model.view?.filter))
          }
        }
        ForEach(Array(trial.enumerated()), id: \.offset) { index, node in
          let key = String(index)
          chip(
            sentence(node), symbol: "hourglass", opens: .filter, isTrial: true, identifier: DatabaseAccessibilityID.chipTrial(key),
            removal: DatabaseAccessibilityID.chipRemoveTrial(key)
          ) {
            model.query.quickFilter = FilterParts.removing(index, from: model.query.quickFilter)
          }
        }
        if !sorts.isEmpty {
          chip(
            sentence(sorts), symbol: "arrow.up.arrow.down", opens: .sort, identifier: DatabaseAccessibilityID.chipSort, removal: DatabaseAccessibilityID.chipRemoveSort
          ) { model.setSorts([]) }
        }
        if snapshot.rows.count != snapshot.totalRows {
          Text("Showing \(snapshot.rows.count) of \(snapshot.totalRows)", tableName: "Database")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .padding(.vertical, Spacing.space1)
        }
      }
      .databasePanel(panel ?? .filter, model: model, isPresented: Binding(get: { panel != nil }, set: { if !$0 { panel = nil } }))
      .padding(.horizontal, model.style == .page ? Spacing.space4 : 0)
      .padding(.bottom, Spacing.space2)
    }
  }

  private func chip(
    _ words: String, symbol: String, opens page: PanelPage, isTrial: Bool = false, identifier: String, removal: String, remove: @escaping () -> Void
  ) -> some View {
    HStack(spacing: 0) {
      Button {
        panel = page
      } label: {
        Label(title: { Text(verbatim: FilterParts.shortened(words)).lineLimit(1) }, icon: { Image(systemName: symbol).foregroundStyle(ShadowColor.textSecondary) })
          .padding(.leading, Spacing.space2)
          .padding(.trailing, Spacing.space1)
          .frame(minHeight: Self.height)
          .contentShape(Rectangle())
      }
      .accessibilityIdentifier(identifier)
      if isTrial || !model.isLocked {
        Button(action: remove) {
          Label(title: { Text("Remove", tableName: "Database") }, icon: { Image(systemName: "xmark") })
            .labelStyle(.iconOnly)
            .imageScale(.small)
            .foregroundStyle(ShadowColor.textSecondary)
            .padding(.trailing, Spacing.space2)
            .padding(.leading, Spacing.space1)
            .frame(minHeight: Self.height)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("Remove \(words)", tableName: "Database"))
        .accessibilityIdentifier(removal)
      }
    }
    .buttonStyle(.plain)
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textPrimary)
    .background { Capsule().fill(ShadowColor.surfaceWell).padding(.vertical, Self.inset) }
  }

  /// The capsule is drawn smaller than what a finger can hit.
  private static var height: CGFloat { ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : 24 }
  private static var inset: CGFloat { ShadowDensity.current == .touch ? Spacing.space1 : 0 }

  private func sentence(_ node: FilterNode) -> String {
    if case .condition(let condition) = node { return FilterWords.sentence(condition, in: snapshot, today: model.today) }
    let conditions = node.conditions
    guard let first = conditions.first else { return String(localized: "Made by a newer version of the app", table: "Database") }
    let words = FilterWords.sentence(first, in: snapshot, today: model.today)
    return conditions.count == 1 ? words : String(localized: "\(words) and \(conditions.count - 1) more", table: "Database")
  }

  private func sentence(_ sorts: [SortRule]) -> String {
    sorts.map { sort in
      let field = snapshot.field(sort.field)
      let name = field.map(DatabaseWords.name) ?? String(localized: "Deleted property", table: "Database")
      return "\(name): \(String(localized: SortWords.name(ascending: sort.isAscending, for: field)))"
    }.joined(separator: ", ")
  }
}
