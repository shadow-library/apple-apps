import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Keeps a page as a template to start others from. The page itself stays as it is.
struct SaveAsTemplateSheet: View {
  let page: PageID
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @State private var source: Source?
  @State private var name = ""
  @State private var takesSubpages = true
  @State private var takesRows = false
  @State private var saving = TemplateSaving()
  @FocusState private var isNaming: Bool

  nonisolated private struct Source: Equatable, Sendable {
    let title: String
    let variant: PageVariant
    let hasSubpages: Bool
    let hasRows: Bool
    /// The database the page is a row of.
    let database: String?

    static func load(_ page: PageID, in reads: IndexReads) throws -> Source {
      guard let record = try reads.page(page) else { throw FolioError.absent(page.ref) }
      let offered = try TemplateParts.offered(by: page, in: reads)
      let database: String? = if case .database(let id) = record.place.container { try reads.page(id)?.title } else { nil }
      return Source(title: record.title, variant: record.variant.known ?? .page, hasSubpages: offered.contains(.subpages), hasRows: offered.contains(.rows), database: database)
    }
  }

  var body: some View {
    Form {
      Section {
        TextField(text: $name, prompt: source.map { Text(verbatim: TemplateWords.pageTitle($0.title)).shadowPrompt() }) { Text("Name", tableName: "Templates") }
          .multilineTextAlignment(.leading)
          .focused($isNaming)
          .accessibilityIdentifier(TemplatesAccessibilityID.saveName)
      } footer: {
        if let source { ShadowSectionFooter(Text(verbatim: outcome(source))) }
      }
      if let source, hasParts {
        Section {
          if source.hasSubpages {
            Toggle(isOn: $takesSubpages) { Text("Include the pages inside it", tableName: "Templates") }.accessibilityIdentifier(TemplatesAccessibilityID.saveSubpages)
          }
          if source.hasRows {
            Toggle(isOn: $takesRows) { Text("Include the rows", tableName: "Templates") }.accessibilityIdentifier(TemplatesAccessibilityID.saveRows)
          }
        }
      }
      if let failure = saving.failure { Section { ShadowValidationMessage(failure.text, identifier: TemplatesAccessibilityID.saveFailure) } }
    }
    .formStyle(.grouped)
    #if os(macOS)
      .frame(minWidth: 420, idealWidth: 460, minHeight: hasParts ? 240 : 140, idealHeight: hasParts ? 260 : 150)
    #endif
    .shadowSheetHeader(
      Text("Save as Template", tableName: "Templates"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Templates"), isDisabled: saving.isWorking, identifier: TemplatesAccessibilityID.saveCancel) { dismiss() },
      confirm: ShadowSheetConfirm(
        Text("Save", tableName: "Templates"), isDisabled: source == nil || saving.isWorking, submitShortcut: true, identifier: TemplatesAccessibilityID.saveConfirm, action: save)
    )
    .shadowSheetStyle(LibraryMetrics.fieldsSheetStyle)
    .interactiveDismissDisabled(saving.isWorking)
    .task { await load() }
    .modifier(TemplateSavingFeedback(saving: saving))
  }

  private var hasParts: Bool { source.map { $0.hasSubpages || $0.hasRows } ?? false }

  private func load() async {
    let page = page
    do {
      source = try await services.workspace.read { reads in try Source.load(page, in: reads) }
      isNaming = true
    } catch {
      saving.show(error)
    }
  }

  private func outcome(_ source: Source) -> String {
    if let database = source.database {
      return String(localized: "It is offered for new rows of \(TemplateWords.pageTitle(database)) and brings this row’s values along.", table: "Templates")
    }
    return switch source.variant {
    case .database: String(localized: "New databases made from it start with its properties and views. This one stays as it is.", table: "Templates")
    case .page, .folder: String(localized: "New pages made from it start with a copy of its content. This page stays as it is.", table: "Templates")
    }
  }

  private func save() {
    guard let source else { return }
    let chosen = name.allSatisfy(\.isWhitespace) ? source.title : name
    var parts = TemplateParts()
    if takesSubpages { parts.insert(.subpages) }
    if takesRows { parts.insert(.rows) }
    saving.save { [services, page, parts] in
      await services.editors.flush(page)
      return try await TemplateWrites(services.workspace).create(from: page, named: chosen, including: parts)
    }
  }
}

/// Keeps blocks of a page as a reusable block.
struct SaveBlocksSheet: View {
  let page: PageID
  let blocks: [BlockID]
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var icon: PageIcon?
  @State private var isChoosingIcon = false
  @State private var saving = TemplateSaving()
  @FocusState private var isNaming: Bool

  var body: some View {
    Form {
      Section {
        HStack(spacing: Spacing.space3) {
          iconButton
          TextField(text: $name, prompt: Text("Name", tableName: "Templates").shadowPrompt()) { Text("Name", tableName: "Templates") }
            .labelsHidden()
            .focused($isNaming)
            .accessibilityIdentifier(TemplatesAccessibilityID.blocksName)
        }
      } footer: {
        ShadowSectionFooter(
          Text("Insert it into any page, as a copy or as the reusable block itself, which changes everywhere at once. The blocks here stay as they are.", tableName: "Templates"))
      }
      if let failure = saving.failure { Section { ShadowValidationMessage(failure.text, identifier: TemplatesAccessibilityID.blocksFailure) } }
    }
    .formStyle(.grouped)
    #if os(macOS)
      .frame(minWidth: 420, idealWidth: 460, minHeight: 140, idealHeight: 150)
    #endif
    .shadowSheetHeader(
      Text("Save as Reusable Block", tableName: "Templates"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Templates"), isDisabled: saving.isWorking, identifier: TemplatesAccessibilityID.blocksCancel) { dismiss() },
      confirm: ShadowSheetConfirm(
        Text("Save", tableName: "Templates"), isDisabled: name.allSatisfy(\.isWhitespace) || saving.isWorking, submitShortcut: true,
        identifier: TemplatesAccessibilityID.blocksConfirm, action: save)
    )
    .shadowSheetStyle(LibraryMetrics.fieldsSheetStyle)
    .interactiveDismissDisabled(saving.isWorking)
    .task { isNaming = true }
    .modifier(TemplateSavingFeedback(saving: saving))
  }

  private var iconButton: some View {
    Button {
      isChoosingIcon = true
    } label: {
      Group {
        if icon == nil {
          Image(systemName: TemplateVariant.block.systemImage).foregroundStyle(ShadowColor.textSecondary)
        } else {
          PageIconView(icon: icon, variant: .page, side: Spacing.space6)
        }
      }
      .frame(width: IconButton.side, height: IconButton.side)
      .background(ShadowColor.bgHover, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
    .buttonStyle(.plain)
    .help(Text("Change the icon", tableName: "Templates"))
    .accessibilityLabel(Text("Icon", tableName: "Templates"))
    .accessibilityHint(Text("Opens the icon picker", tableName: "Templates"))
    .accessibilityIdentifier(TemplatesAccessibilityID.blocksIcon)
    .popover(isPresented: $isChoosingIcon) {
      IconPicker(
        selection: Binding {
          icon
        } set: { chosen in
          icon = chosen
          isChoosingIcon = false
        }, isNewer: false
      )
      .templateIconPicker()
    }
    .iconPictures()
  }

  private func save() {
    saving.save { [services, page, blocks, name, icon] in
      await services.editors.flush(page)
      return try await TemplateWrites(services.workspace).create(fromBlocks: blocks, of: page, named: name, icon: icon)
    }
  }
}

/// A template being saved from a sheet: it stays open with the reason when that fails, and closes with a way to the template when it is there.
@MainActor
@Observable
final class TemplateSaving {
  private(set) var isWorking = false
  private(set) var failure: PresentedError?
  private(set) var saved: TemplateRecord?

  func save(_ work: @escaping @MainActor () async throws -> TemplateRecord) {
    guard !isWorking else { return }
    isWorking = true
    failure = nil
    Task {
      do {
        saved = try await work()
      } catch {
        show(error)
      }
      isWorking = false
    }
  }

  func show(_ error: any Error) {
    if !(error is CancellationError) { failure = FolioErrors.presented(error, headline: TemplateErrors.headline) }
  }
}

private struct TemplateSavingFeedback: ViewModifier {
  let saving: TemplateSaving
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.dismiss) private var dismiss

  func body(content: Content) -> some View {
    content.onChange(of: saving.saved) { _, saved in
      guard let saved else { return }
      let open = ShadowToastButton(LocalizedStringResource("Open", table: "Templates"), identifier: TemplatesAccessibilityID.toastOpen) { [window] in
        window.navigator.push(.template(saved.id))
      }
      let name = TemplateWords.name(saved.name)
      window.say(LocalizedStringResource("Saved “\(name)” to your templates", table: "Templates"), systemImage: "checkmark", intent: .success, action: open)
      dismiss()
    }
  }
}
