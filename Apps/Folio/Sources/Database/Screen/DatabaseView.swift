import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A database with its views, on its own page or in the text of another one.
struct DatabaseView: View {
  let database: PageID
  let style: DatabaseStyle
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  private struct Identity: Hashable {
    let database: PageID
    let style: DatabaseStyle
  }

  var body: some View {
    DatabaseScreen(model: DatabaseModel(database: database, style: style, services: services, window: window)).id(Identity(database: database, style: style))
  }
}

private struct DatabaseScreen: View {
  @State private var model: DatabaseModel
  @Environment(\.undoManager) private var undoManager

  init(model: DatabaseModel) {
    _model = State(initialValue: model)
  }

  var body: some View {
    content
      .task(id: model.loading) { await model.observe() }
      .onChange(of: model.services.day.today) { _, day in model.query.day = day }
      .onChange(of: undoManager, initial: true) { _, manager in model.changes.undoManager = manager }
  }

  @ViewBuilder
  private var content: some View {
    if model.isGone {
      ShadowContentUnavailable(
        Text("This database is gone", tableName: "Database"), systemImage: "tablecells",
        message: Text("It was deleted for good, here or on another device.", tableName: "Database"), identifier: DatabaseAccessibilityID.gone)
    } else if let snapshot = model.snapshot {
      loaded(snapshot)
    } else if let failure = model.failure {
      ShadowContentUnavailable(
        Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }, identifier: DatabaseAccessibilityID.failed
      ) {
        Button {
          model.tryAgain()
        } label: {
          Text("Try Again", tableName: "Database")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(DatabaseAccessibilityID.tryAgain)
      }
    } else {
      ShadowLoading(Text("Loading", tableName: "Database"), extent: model.style == .page ? .fill : .inline)
    }
  }

  private func loaded(_ snapshot: DatabaseSnapshot) -> some View {
    let shown = model.shown(snapshot)
    return VStack(alignment: .leading, spacing: 0) {
      DatabaseBar(model: model, snapshot: snapshot)
      if let failure = model.failure {
        ShadowCallout(
          Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: DatabaseAccessibilityID.failed
        ) {
          Button {
            model.tryAgain()
          } label: {
            Text("Try Again", tableName: "Database")
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.tryAgain)
        }
        .padding(.horizontal, Spacing.space4)
        .padding(.bottom, Spacing.space2)
      }
      DatabaseChips(model: model, snapshot: snapshot)
      if DatabaseKit.suits(snapshot) { DatabaseKitBar(model: model) }
      DatabaseLayoutView(model: model, snapshot: shown)
        .frame(maxWidth: .infinity, maxHeight: model.style == .page ? .infinity : nil, alignment: .topLeading)
      if model.style != .page { InlineFooter(model: model, snapshot: snapshot, omitted: shown.omittedRows) }
    }
    .shadowFont(.body)
    .safeAreaBar(edge: .bottom) { if !model.selection.isEmpty { SelectionBar(model: model, snapshot: snapshot) } }
    .shadowAnimation(.fast, value: model.selection.isEmpty)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(DatabaseAccessibilityID.screen)
  }
}

/// Offers what most databases begin with while there is nothing in this one.
private struct DatabaseKitBar: View {
  let model: DatabaseModel
  @State private var isHidden = false

  var body: some View {
    if !isHidden {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        HStack {
          PanelHeading(Text("Start with", tableName: "Database"))
          Spacer(minLength: 0)
          IconButton(title: Text("Hide Suggestions", tableName: "Database"), systemImage: "xmark", identifier: DatabaseAccessibilityID.kitHide) { isHidden = true }
            .foregroundStyle(ShadowColor.textSecondary)
        }
        ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space2) {
          ForEach(DatabaseKit.allCases) { kit in
            Button {
              apply(kit)
            } label: {
              Label(title: { Text(kit.name) }, icon: { Image(systemName: kit.symbol) })
            }
            .buttonStyle(.shadowBordered)
            .controlSize(.small)
            .accessibilityIdentifier(DatabaseAccessibilityID.kit(kit.rawValue))
          }
        }
        PanelNote(Text("Adds the properties and views that suit it. You can change all of them.", tableName: "Database"))
      }
      .padding(Spacing.space4)
    }
  }

  private func apply(_ kit: DatabaseKit) {
    let (database, workspace) = (model.database, model.services.workspace)
    isHidden = true
    model.window.perform(DatabaseErrors.headline) { try await kit.apply(to: database, in: workspace) }
  }
}

/// Under a database in a page: the rest of its rows, and the way to its own page.
private struct InlineFooter: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let omitted: Int

  var body: some View {
    HStack(spacing: Spacing.space3) {
      if omitted > 0 {
        Button {
          model.showMore()
        } label: {
          Text("Show More", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.showMore)
        Text("\(omitted) more rows", tableName: "Database").foregroundStyle(ShadowColor.textSecondary)
      }
      Spacer(minLength: 0)
      Button {
        model.window.navigator.push(.page(model.database))
      } label: {
        Text("Open as Page", tableName: "Database")
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.openAsPage)
    }
    .buttonStyle(.shadowPlain)
    .controlSize(.small)
    .shadowFont(.footnote)
    .padding(.top, Spacing.space1)
  }
}
