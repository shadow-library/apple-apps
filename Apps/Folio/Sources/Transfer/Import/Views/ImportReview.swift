import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What the files hold and where it goes, before anything is written.
struct ImportReview: View {
  @Bindable var model: ImportModel
  let draft: ImportDraft
  @State private var isChoosingPlace = false
  @Environment(FolioServices.self) private var services
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    List {
      notes
      if draft.isEmpty { nothing } else { summary }
      if !draft.isEmpty {
        destination
        reading
      }
      ImportFindingsSections(findings: draft.findings)
      ImportOutlineSection(model: model)
    }
    .shadowListStyle(.grouped)
    #if !os(macOS)
      .sheet(isPresented: $isChoosingPlace) {
        placePicker
        .shadowSheetHeader(
          Text("Location", tableName: "Import"), contentInsets: .none,
          cancel: ShadowSheetCancel(Text("Done", tableName: "Import"), systemImage: "checkmark", identifier: ImportAccessibilityID.placeDone) { isChoosingPlace = false }
        )
        .shadowSheetStyle(.form)
        .environment(services)
        .shadowTheme()
      }
    #endif
  }

  // What there is.

  @ViewBuilder
  private var notes: some View {
    if let failure = model.failure {
      Section {
        ShadowCallout(
          Text(verbatim: failure.headline),
          message: model.isNothingAdded ? Text("Nothing was added to your workspace.", tableName: "Import") : failure.detail.map { Text(verbatim: $0) }, intent: .danger,
          identifier: ImportAccessibilityID.reviewFailure
        ) {
          if model.isUnguarded {
            Button {
              model.start(in: services, withoutBackup: true)
            } label: {
              Text("Import Without a Backup", tableName: "Import")
            }
            .accessibilityIdentifier(ImportAccessibilityID.reviewWithoutBackup)
          }
        }
        .listRowSeparator(.hidden)
      }
    } else if model.isNothingAdded {
      Section {
        ShadowCallout(
          Text("The import was stopped", tableName: "Import"), message: Text("Nothing was added to your workspace.", tableName: "Import"),
          identifier: ImportAccessibilityID.reviewNothingAdded
        ) {}
        .listRowSeparator(.hidden)
      }
    }
    if model.leftSome {
      Section {
        ShadowCallout(
          Text("Some pages may still be there", tableName: "Import"),
          message: Text("Not everything that was added could be taken back. Look at the end of the location you chose, and in the trash.", tableName: "Import"), intent: .warning,
          identifier: ImportAccessibilityID.reviewSomeLeft
        ) {}
        .listRowSeparator(.hidden)
      }
    }
  }

  private var nothing: some View {
    Section {
      ShadowContentUnavailable(
        Text("Nothing to import", tableName: "Import"), systemImage: "tray", message: Text("None of these files can become a page.", tableName: "Import"),
        identifier: ImportAccessibilityID.reviewNothing
      ) { others }
      .frame(maxWidth: .infinity)
      .listRowSeparator(.hidden)
    }
  }

  private var summary: some View {
    Section {
      HStack(alignment: .top, spacing: Spacing.space3) {
        ShadowSymbolTile(systemImage: "square.and.arrow.down")
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: ImportWords.origin(draft)).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: ImportWords.summary(of: draft.totals)).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.vertical, Spacing.space1)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(ImportAccessibilityID.reviewSummary)
      others
    }
  }

  private var others: some View {
    Button {
      model.chooseAgain()
    } label: {
      Text("Choose Other Files…", tableName: "Import")
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(ImportAccessibilityID.reviewOthers)
  }

  // Where it goes.

  private var destination: some View {
    Section {
      Button {
        isChoosingPlace = true
      } label: {
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1)) : AnyLayout(HStackLayout(spacing: Spacing.space2))
        HStack(spacing: Spacing.space2) {
          layout {
            Text("Location", tableName: "Import").foregroundStyle(ShadowColor.textPrimary)
            Text(verbatim: placeName)
              .foregroundStyle(ShadowColor.textSecondary)
              .lineLimit(isStacked ? 4 : 2)
              .truncationMode(.middle)
              .multilineTextAlignment(isStacked ? .leading : .trailing)
              .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .trailing)
          }
          Image(systemName: "chevron.up.chevron.down").shadowFont(.caption).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
        }
        .shadowFont(.body)
        .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier(ImportAccessibilityID.place)
      #if os(macOS)
        .popover(isPresented: $isChoosingPlace, arrowEdge: .bottom) {
          placePicker
          .padding(Spacing.space3)
          .frame(width: ImportMetrics.picker.width, height: ImportMetrics.picker.height)
          .environment(services)
          .shadowTheme()
        }
      #endif
      Toggle(isOn: $model.isInFolder) {
        if holdsFolders { Text("Put everything in a new folder", tableName: "Import") } else { Text("Put everything in a new page", tableName: "Import") }
      }
      .accessibilityIdentifier(ImportAccessibilityID.folder)
      if model.isInFolder {
        TextField(text: $model.folderTitle, prompt: Text(verbatim: model.folderName).shadowPrompt()) { Text("Name", tableName: "Import") }
          .multilineTextAlignment(.leading)
          .accessibilityIdentifier(ImportAccessibilityID.folderTitle)
      }
    } header: {
      ShadowSectionHeader(Text("Where it goes", tableName: "Import"))
    } footer: {
      if !holdsFolders, draft.totals.folders > 0 { ShadowSectionFooter(Text("Folders can’t be inside a page, so they become pages there.", tableName: "Import")) }
    }
  }

  private var placePicker: some View { PagePicker(selection: $model.container, places: .pages) { isChoosingPlace = false } }

  private var holdsFolders: Bool {
    guard let parent = model.container.parent else { return true }
    return services.library.summary(of: parent)?.variant.known == .folder
  }

  private var placeName: String {
    guard let parent = model.container.parent else { return PageWords.workspace }
    guard let tree = services.library.tree, let page = services.library.summary(of: parent) else { return PageWords.untitled }
    return PageWords.path(tree.ancestors(of: parent).compactMap { tree[$0] } + [page])
  }

  // How to read it.

  @ViewBuilder
  private var reading: some View {
    let unclear = draft.findings.first { $0.kind == .warning(.unclearDates) }
    let asksForDates = unclear != nil || model.choices.dayOrder != nil
    if asksForDates || draft.hasPlainTables || model.choices.hasHeaderRow != nil {
      Section {
        if asksForDates {
          Picker(selection: choice(\.dayOrder)) {
            Text("Keep as Text", tableName: "Import").tag(ColumnTypeGuesser.DayOrder?.none).accessibilityIdentifier(ImportAccessibilityID.dayOrderOption("text"))
            Text("Month First", tableName: "Import").tag(ColumnTypeGuesser.DayOrder?.some(.monthFirst)).accessibilityIdentifier(ImportAccessibilityID.dayOrderOption("month-first"))
            Text("Day First", tableName: "Import").tag(ColumnTypeGuesser.DayOrder?.some(.dayFirst)).accessibilityIdentifier(ImportAccessibilityID.dayOrderOption("day-first"))
          } label: {
            VStack(alignment: .leading, spacing: Spacing.space05) {
              Text("Dates such as 3/9/2026", tableName: "Import")
              if let columns = unclear.map(Self.columns), !columns.isEmpty { Text(verbatim: columns).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(2) }
            }
          }
          .pickerStyle(.menu)
          .accessibilityIdentifier(ImportAccessibilityID.dayOrder)
        }
        if draft.hasPlainTables || model.choices.hasHeaderRow != nil {
          Picker(selection: choice(\.hasHeaderRow)) {
            Text("Automatic", tableName: "Import").tag(Bool?.none)
            Text("Column Names", tableName: "Import").tag(Bool?.some(true))
            Text("Values", tableName: "Import").tag(Bool?.some(false))
          } label: {
            Text("First row of each table", tableName: "Import")
          }
          .pickerStyle(.menu)
          .accessibilityIdentifier(ImportAccessibilityID.headerRow)
        }
      } header: {
        HStack(spacing: Spacing.space2) {
          ShadowSectionHeader(Text("How to read it", tableName: "Import"))
          if model.isRereading { ProgressView().controlSize(.mini).accessibilityLabel(Text("Loading", tableName: "Import")) }
        }
      }
    }
  }

  private func choice<Value>(_ path: WritableKeyPath<ImportChoices, Value>) -> Binding<Value> {
    Binding {
      model.choices[keyPath: path]
    } set: { value in
      var choices = model.choices
      choices[keyPath: path] = value
      model.choose(choices, in: services.workspace)
    }
  }

  private static func columns(_ finding: ImportFinding) -> String {
    var seen = Set<String>()
    return finding.places.map(\.detail).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(5).formatted(.list(type: .and, width: .narrow))
  }
}
