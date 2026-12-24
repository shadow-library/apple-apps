import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Templates that can still be taken back. They go for good after as long as the trash keeps pages.
struct DeletedTemplatesSheet: View {
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @State private var list = ReadObserver<Shown>()
  @State private var removing: DeletedTemplates.Item?
  @State private var failure: PresentedError?
  @State private var attempt = 0

  nonisolated private struct Shown: Equatable, Sendable {
    let templates: [DeletedTemplates.Item]
    let days: Int
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 360, idealHeight: 440)
      #endif
      .shadowSheetHeader(
        Text("Recently Deleted", tableName: "Templates"), contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Done", tableName: "Templates"), identifier: TemplatesAccessibilityID.deletedDone) { dismiss() }
      )
      .shadowSheetStyle(.form)
      .task(id: attempt) {
        await list.run {
          services.workspace.observe([.template, .settings]) { reads in
            Shown(templates: try DeletedTemplates.load(in: reads).templates, days: try reads.settings().trashDays)
          }
        }
      }
      .confirmationDialog(
        Text("Delete this template for good?", tableName: "Templates"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
        titleVisibility: .visible, presenting: removing
      ) { item in
        Button(role: .destructive) {
          perform { try await TemplateWrites($0).deleteForever(item.id) }
        } label: {
          Text("Delete for Good", tableName: "Templates")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(TemplatesAccessibilityID.deletedConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Templates")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(TemplatesAccessibilityID.deletedCancel)
      } message: { item in
        if item.template.variant == .block {
          Text("“\(TemplateWords.name(item.template.name))” can’t be brought back. Pages that show it keep a copy of their own.", tableName: "Templates")
        } else {
          Text("“\(TemplateWords.name(item.template.name))” can’t be brought back. Pages made from it stay.", tableName: "Templates")
        }
      }
  }

  @ViewBuilder
  private var content: some View {
    switch list.state {
    case .loading: ShadowLoading(Text("Loading templates", tableName: "Templates"))
    case .failed(let error):
      ShadowContentUnavailable(
        Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: TemplatesAccessibilityID.deletedFailed
      ) {
        Button {
          attempt += 1
        } label: {
          Text("Try Again", tableName: "Templates")
        }
        .accessibilityIdentifier(TemplatesAccessibilityID.deletedTryAgain)
      }
    case .loaded(let shown) where shown.templates.isEmpty:
      ShadowContentUnavailable(
        Text("No deleted templates", tableName: "Templates"), systemImage: "trash", message: Text("Templates you delete can be brought back from here.", tableName: "Templates"),
        identifier: TemplatesAccessibilityID.deletedEmpty)
    case .loaded(let shown): rows(shown)
    }
  }

  private func rows(_ shown: Shown) -> some View {
    List {
      if let failure { Section { ShadowValidationMessage(failure.text, identifier: TemplatesAccessibilityID.deletedFailure) } }
      Section {
        ForEach(shown.templates) { item in row(item) }
      } footer: {
        if shown.days > 0 { Text("They stay here for at least \(shown.days) days. Then they are deleted for good.", tableName: "Templates") }
      }
    }
    .scrollContentBackground(.hidden)
  }

  private func row(_ item: DeletedTemplates.Item) -> some View {
    HStack(spacing: Spacing.space3) {
      PageIconView(icon: item.template.icon, variant: item.template.variant.known?.pageVariant ?? .page, side: Spacing.space6)
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: TemplateWords.name(item.template.name)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
        Text("Deleted \(item.deletedAt.formatted(date: .abbreviated, time: .omitted))", tableName: "Templates").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      Button {
        perform { try await TemplateWrites($0).restore(item.id) }
      } label: {
        Text("Restore", tableName: "Templates")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityLabel(Text("Restore \(TemplateWords.name(item.template.name))", tableName: "Templates"))
      .accessibilityIdentifier(TemplatesAccessibilityID.deletedRestore(item.id))
      IconButton(
        title: Text("Delete for Good…", tableName: "Templates"), systemImage: "trash", identifier: TemplatesAccessibilityID.deletedRemove(item.id), role: .destructive
      ) {
        removing = item
      }
    }
  }

  /// A failure is said here, since the window's alert has no place over a sheet.
  private func perform(_ work: @escaping @Sendable (FolioWorkspace) async throws -> Void) {
    let workspace = services.workspace
    failure = nil
    Task {
      do {
        try await work(workspace)
        // A template deleted for good was in no table of the index, so nothing tells the observation.
        attempt += 1
      } catch {
        failure = FolioErrors.presented(error, headline: TemplateErrors.headline)
      }
    }
  }
}
