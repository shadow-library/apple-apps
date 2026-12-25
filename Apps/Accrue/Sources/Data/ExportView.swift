import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

struct ExportView: View {
  @State private var model: ExportModel

  init(context: AccrueScreenContext) {
    _model = State(initialValue: ExportModel(context: context))
  }

  var body: some View {
    List {
      Section {
        Text("One archive with every record you have created, in formats you can open without this app. Exporting changes nothing.", tableName: "Data")
          .shadowFont(.subheadline)
        ShadowCallout(
          Text("The archive is not encrypted", tableName: "Data"),
          message: Text(
            "It includes everything Shadow Accrue keeps on this device, as plain JSON with your receipt images beside it. Anyone who has the file can read it, so keep it somewhere only you can open.",
            tableName: "Data"),
          intent: .warning, systemImage: "lock.open", identifier: DataAccessibilityID.exportEncryptionNote)
      }
      stageSection
      VaultContentsSections(load: model.contents)
      Section {
        Text(
          "Shadow Accrue builds the archive on this device and hands it to you; nothing is uploaded. The copy waiting here is removed when you clear it, leave this screen or next open Shadow Accrue, so save or share it first. There is no library of past archives to keep — prepare a fresh one whenever you want.",
          tableName: "Data"
        )
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
      } header: {
        Text("Where the archive goes", tableName: "Data").foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .navigationTitle(Text("Export Your Data", tableName: "Data"))
    .shadowScreen(.pushed)
    .task { await model.load() }
    .onAppear { model.appeared() }
    .onDisappear { model.disappeared() }
    .fileExporter(
      isPresented: $model.isSaving, item: model.file, contentTypes: [.zip], defaultFilename: model.file?.url.lastPathComponent,
      onCompletion: { model.saved($0) })
  }

  @ViewBuilder
  private var stageSection: some View {
    Section {
      switch model.stage {
      case .idle:
        prepareButton(Text("Prepare the Export", tableName: "Data"), id: DataAccessibilityID.exportPrepare)
        Text("Usually under a minute.", tableName: "Data").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      case .preparing:
        HStack(spacing: Spacing.space3) {
          ProgressView()
          Text("Collecting your records.", tableName: "Data")
        }
        .accessibilityIdentifier(DataAccessibilityID.exportPreparing)
      case .ready(let archive):
        ready(archive)
      case .failed(let error):
        ShadowCallout(Text("Did not finish", tableName: "Data"), message: error.text, intent: .warning).accessibilityIdentifier(DataAccessibilityID.exportFailed)
        prepareButton(Text("Try Again", tableName: "Data"), id: DataAccessibilityID.exportTryAgain)
      }
    } header: {
      Text("Export everything", tableName: "Data").foregroundStyle(ShadowColor.textSecondary)
    }
  }

  @ViewBuilder
  private func ready(_ archive: AccrueExportArchive) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ShadowBadge(Text("Ready", tableName: "Data"), intent: .success).accessibilityIdentifier(DataAccessibilityID.exportReady)
      Text("A zip archive: your records as JSON, with your receipt images as files.", tableName: "Data")
      Text(verbatim: archive.fileName).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).textSelection(.enabled)
    }
    if archive.missingImages > 0 {
      LabeledContent {
        Text(archive.missingImages, format: .number).foregroundStyle(ShadowColor.textSecondary)
      } label: {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text("Receipt images not on this device", tableName: "Data")
          Text("The archive lists these receipts without their image. Open each one on this device first to bring its image here.", tableName: "Data")
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .accessibilityIdentifier(DataAccessibilityID.exportMissingImages)
    }
    Button {
      model.isSaving = true
    } label: {
      Text("Save the Archive…", tableName: "Data")
    }
    .buttonStyle(.shadowFilled)
    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    .accessibilityIdentifier(DataAccessibilityID.exportSave)
    if let file = model.file {
      ShareLink(item: file, preview: SharePreview(Text(verbatim: archive.fileName))) {
        Text("Share…", tableName: "Data")
      }
      .accessibilityIdentifier(DataAccessibilityID.exportShare)
    }
    if let failure = model.saveFailure { ShadowValidationMessage(failure.text, identifier: DataAccessibilityID.exportSaveFailure) }
    Button(role: .destructive) {
      model.clear()
    } label: {
      Text("Clear", tableName: "Data").dangerLabel()
    }
    .accessibilityIdentifier(DataAccessibilityID.exportClear)
  }

  private func prepareButton(_ title: Text, id: String) -> some View {
    Button {
      Task { await model.prepare() }
    } label: {
      title
    }
    .buttonStyle(.shadowFilled)
    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    .accessibilityIdentifier(id)
  }
}

#Preview {
  if let context = try? AccrueScreenContext.inMemory() {
    NavigationStack {
      ExportView(context: context)
    }
    .shadowTheme()
  }
}
