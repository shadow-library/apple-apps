import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Puts in a reusable block: kept the same everywhere it is, or as blocks of this page's own.
struct ReusableSheet: View {
  let context: BlockContext
  @State private var list = ReadObserver<[TemplateSummary]>()
  @State private var attempt = 0
  @State private var isSynced = true
  @State private var isBusy = false
  @State private var failure: PresentedError?
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: Spacing.space3) {
      Picker(selection: $isSynced) {
        Text("Synced", tableName: "Blocks").tag(true)
        Text("A Copy", tableName: "Blocks").tag(false)
      } label: {
        Text("Insert as", tableName: "Blocks")
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .accessibilityIdentifier(BlocksAccessibilityID.reusableMode)
      (isSynced
        ? Text("Shows the original. A change to it is seen on every page that shows it.", tableName: "Blocks")
        : Text("Puts the blocks into this page, where you can change them freely.", tableName: "Blocks"))
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
      if let failure {
        ShadowCallout(Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: BlocksAccessibilityID.reusableFailure)
      }
      content
    }
    .padding(.horizontal, Spacing.space4)
    .frame(maxWidth: .infinity, minHeight: 360, alignment: .top)
    .task(id: attempt) { await list.run { services.workspace.observe([.template, .page]) { try TemplateList.load(in: $0).reusableBlocks } } }
    .shadowSheetHeader(
      Text("Reusable Block", tableName: "Blocks"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Blocks"), identifier: BlocksAccessibilityID.reusableCancel) { dismiss() }
    )
    .shadowSheetStyle(.form)
  }

  @ViewBuilder
  private var content: some View {
    switch list.state {
    case .loading: ShadowLoading(Text("Loading", tableName: "Blocks"))
    case .failed(let failure):
      ShadowContentUnavailable(
        Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }, identifier: BlocksAccessibilityID.reusableError
      ) {
        Button {
          attempt += 1
        } label: {
          Text("Try Again", tableName: "Blocks")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(BlocksAccessibilityID.reusableTryAgain)
      }
    case .loaded(let templates) where templates.isEmpty:
      ShadowContentUnavailable(
        Text("No reusable blocks yet", tableName: "Blocks"), systemImage: "square.on.square.dashed",
        message: Text("Select blocks and choose “Save as Reusable Block…” from their menu.", tableName: "Blocks"), identifier: BlocksAccessibilityID.reusableEmpty)
    case .loaded(let templates):
      ScrollView { LazyVStack(spacing: 0) { ForEach(templates, content: row) }.padding(.bottom, Spacing.space4) }
    }
  }

  private func row(_ template: TemplateSummary) -> some View {
    Button {
      insert(template)
    } label: {
      HStack(spacing: Spacing.space3) {
        PageIconView(icon: template.icon ?? .symbol("square.on.square.dashed", nil), variant: .page)
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: template.name.isEmpty ? String(localized: "Untitled", table: "Blocks") : template.name).shadowFont(.body).lineLimit(1)
          if !template.summary.isEmpty { Text(verbatim: template.summary).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(2) }
        }
        Spacer(minLength: 0)
      }
      .frame(minHeight: ShadowMetrics.tapTarget)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(isBusy)
    .accessibilityIdentifier(BlocksAccessibilityID.reusable(template.id))
  }

  private func insert(_ template: TemplateSummary) {
    let model = context.model
    guard !isBusy else { return }
    isBusy = true
    failure = nil
    Task {
      do {
        if isSynced {
          let block = try await SyncedBlocks(services.workspace).block(template.id, for: model.page)
          model.show(block, at: model.editor.selection.blockIDs.last)
        } else {
          let language = TemplateLanguage(.current, yes: String(localized: "Yes", table: "Blocks"), no: String(localized: "No", table: "Blocks"))
          let blocks = try await TemplateRunner(services.workspace, language: language).blocks(of: template.id, for: model.page)
          model.perform { $0.put(blocks, after: $0.selection.blockIDs.last) }
        }
        dismiss()
      } catch {
        failure = FolioErrors.presented(error, headline: { _ in String(localized: "The reusable block could not be inserted.", table: "Blocks") })
        isBusy = false
      }
    }
  }
}
