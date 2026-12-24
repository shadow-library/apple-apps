import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The format, what goes into the file and how much that is.
struct ExportForm: View {
  @Bindable var model: ExportModel
  let failure: PresentedError?

  var body: some View {
    Form {
      if let failure {
        Section {
          ShadowCallout(
            Text("The file was not made", tableName: "Transfer"), message: failure.text, intent: .danger, identifier: TransferAccessibilityID.exportFailed)
        }
      }
      format
      ExportOptionsSection(model: model)
      amount
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
  }

  @ViewBuilder
  private var format: some View {
    if model.kinds.count > 1 {
      Section {
        Picker(selection: $model.choices.kind) {
          ForEach(model.kinds) { kind in
            Label(title: { Text(kind.title) }, icon: { Image(systemName: kind.symbol) })
              .tag(kind)
              .accessibilityIdentifier(TransferAccessibilityID.exportFormatOption(kind.rawValue))
          }
        } label: {
          Text("Format", tableName: "Transfer")
        }
        .accessibilityIdentifier(TransferAccessibilityID.exportFormat)
        Text(model.choices.kind.summary)
          .shadowFont(.subheadline)
          .foregroundStyle(ShadowColor.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier(TransferAccessibilityID.exportSummary(model.choices.kind.rawValue))
      } footer: {
        if model.choices.kind == .pages || model.choices.kind == .backup {
          Text("It is not encrypted, so anyone who has the file can read it.", tableName: "Transfer")
        }
      }
    }
  }

  @ViewBuilder
  private var amount: some View {
    if let overview = model.overview {
      let counts = overview.counts
      Section {
        CountRow(counts.pages, Text("Pages", tableName: "Transfer"))
        CountRow(counts.databases, Text("Databases", tableName: "Transfer"))
        CountRow(counts.rows, Text("Rows", tableName: "Transfer"))
        if takesFiles, counts.attachments > 0 {
          LabeledContent {
            Text(verbatim: "\(counts.attachments.formatted()) · \(Int64(overview.attachmentBytes).formatted(.byteCount(style: .file)))")
          } label: {
            Text("Attachments", tableName: "Transfer")
          }
        }
      } header: {
        Text("In this file", tableName: "Transfer")
      } footer: {
        if takesFiles, overview.distantAttachments > 0 {
          if model.canFetch {
            Text("\(overview.distantAttachments) attachments are not on this device and are downloaded first.", tableName: "Transfer")
          } else {
            Text("\(overview.distantAttachments) attachments are not on this device and will be missing.", tableName: "Transfer")
          }
        }
      }
    }
  }

  private var takesFiles: Bool {
    switch model.choices.kind {
    case .csv: false
    case .pages, .backup: true
    case .pdf, .markdown, .html: model.choices.includesAttachments
    }
  }
}

/// What can be chosen for the format; nothing for a file that always holds everything.
private struct ExportOptionsSection: View {
  @Bindable var model: ExportModel

  var body: some View {
    switch model.choices.kind {
    case .pdf:
      Section {
        subpages
        attachments(Text("Include pictures", tableName: "Transfer"))
        properties
        Toggle(isOn: $model.hasContents) { Text("Include a table of contents", tableName: "Transfer") }.accessibilityIdentifier(TransferAccessibilityID.exportContents)
        if let rows = model.overview?.counts.rows, rows > ExportOptions().rowLimit {
          Toggle(isOn: $model.choices.hasEveryRow) {
            Text("Every row of long databases", tableName: "Transfer")
            Text("Otherwise a table ends after \(ExportOptions().rowLimit) rows and says how many there are.", tableName: "Transfer")
          }
          .accessibilityIdentifier(TransferAccessibilityID.exportEveryRow)
        }
      }
      paper
    case .markdown:
      Section {
        subpages
        attachments(Text("Include attachments", tableName: "Transfer"))
        properties
      } footer: {
        if !model.choices.includesProperties {
          Text("Without them, Shadow Folio can bring back only what a text file says.", tableName: "Transfer")
        }
      }
    case .html:
      Section {
        subpages
        attachments(Text("Include attachments", tableName: "Transfer"))
        properties
      }
    case .csv: values
    case .pages: databases
    case .backup: EmptyView()
    }
  }

  @ViewBuilder
  private var subpages: some View {
    if let subject = model.subject, subject.subpages == .asked {
      Toggle(isOn: $model.choices.includesSubpages) {
        subject.pages.count == 1 ? Text("Include the pages inside it", tableName: "Transfer") : Text("Include the pages inside them", tableName: "Transfer")
      }
      .accessibilityIdentifier(TransferAccessibilityID.exportSubpages)
    }
  }

  @ViewBuilder
  private func attachments(_ title: Text) -> some View {
    if let overview = model.overview, overview.counts.attachments > 0 {
      Toggle(isOn: $model.choices.includesAttachments) { title }.accessibilityIdentifier(TransferAccessibilityID.exportAttachments)
    }
  }

  private var properties: some View {
    Toggle(isOn: $model.choices.includesProperties) {
      Text("Include properties", tableName: "Transfer")
      Text("Icons, covers, tags, summaries, dates and the values of rows.", tableName: "Transfer")
    }
    .accessibilityIdentifier(TransferAccessibilityID.exportProperties)
  }

  private var paper: some View {
    Section {
      Picker(selection: $model.choices.sheet.paper) {
        Text(verbatim: "A4").tag(SheetSetup.Paper.a4)
        Text("US Letter", tableName: "Transfer").tag(SheetSetup.Paper.letter)
      } label: {
        Text("Paper size", tableName: "Transfer")
      }
      .accessibilityIdentifier(TransferAccessibilityID.exportPaper)
      Picker(selection: $model.choices.sheet.isLandscape) {
        Text("Portrait", tableName: "Transfer").tag(false)
        Text("Landscape", tableName: "Transfer").tag(true)
      } label: {
        Text("Orientation", tableName: "Transfer")
      }
      .accessibilityIdentifier(TransferAccessibilityID.exportOrientation)
      Picker(selection: $model.choices.sheet.margins) {
        Text("Narrow", tableName: "Transfer").tag(SheetSetup.Margins.narrow)
        Text("Normal", tableName: "Transfer").tag(SheetSetup.Margins.normal)
        Text("Wide", tableName: "Transfer").tag(SheetSetup.Margins.wide)
      } label: {
        Text("Margins", tableName: "Transfer")
      }
      .accessibilityIdentifier(TransferAccessibilityID.exportMargins)
    }
  }

  private var values: some View {
    Section {
      Picker(selection: $model.choices.values) {
        Text("As you see them", tableName: "Transfer").tag(ValueText.Form.display)
        Text("For other programs", tableName: "Transfer").tag(ValueText.Form.data)
      } label: {
        Text("Numbers and dates", tableName: "Transfer")
        valuesNote
      }
      .accessibilityIdentifier(TransferAccessibilityID.exportValues)
      Toggle(isOn: $model.choices.protectsFormulas) {
        Text("Keep texts from running as formulas", tableName: "Transfer")
        Text("A spreadsheet takes a text that begins with = for a formula. An apostrophe before it prevents that.", tableName: "Transfer")
      }
      .accessibilityIdentifier(TransferAccessibilityID.exportFormulas)
    }
  }

  private var valuesNote: Text {
    model.choices.values == .data
      ? Text("The same in every language, such as 2026-03-09 and 1234.5.", tableName: "Transfer") : Text("Written the way your device shows them.", tableName: "Transfer")
  }

  @ViewBuilder
  private var databases: some View {
    if model.subject?.databasesOfRows.isEmpty == false {
      Section {
        Toggle(isOn: $model.choices.takesDatabases) {
          Text("Take the whole database", tableName: "Transfer")
          Text("A row’s values belong to its database. On its own, a row keeps only its text and what is inside it.", tableName: "Transfer")
        }
        .accessibilityIdentifier(TransferAccessibilityID.exportDatabases)
      }
    }
  }
}
