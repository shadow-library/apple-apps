import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A page's versions by day, what each one holds and what changed since, and the ways back.
struct HistorySheet: View {
  let page: PageID
  @Environment(FolioServices.self) private var services

  var body: some View { HistoryContent(page: page, services: services) }
}

/// What the sheet asks before it does anything.
private struct HistoryQuestions {
  /// Nil for the page as it is now, which is kept under the name.
  var naming: Naming?
  var name = ""
  var restoring: VersionSummary?
  var deleting: VersionSummary?

  enum Naming {
    case page
    case version(VersionSummary)
  }
}

private struct HistoryContent: View {
  private nonisolated static let wide: CGFloat = 640

  @State private var model: HistoryModel
  @State private var work = HistoryWork()
  @State private var questions = HistoryQuestions()
  /// Nil until the sheet has been measured.
  @State private var isWide: Bool?
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(FolioNavigator.self) private var navigator
  @Environment(\.dismiss) private var dismiss

  init(page: PageID, services: FolioServices) {
    _model = State(initialValue: HistoryModel(page: page, services: services))
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onGeometryChange(for: Bool.self, of: { $0.size.width >= Self.wide }, action: { isWide = $0 })
      .shadowSheetHeader(
        Text("Version History", tableName: "History"), subtitle: model.record.map { Text(verbatim: HistoryWords.title($0.title)) }, contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Done", tableName: "History"), systemImage: "checkmark", identifier: HistoryAccessibilityID.done) { dismiss() }
      )
      #if os(macOS)
        .frame(minWidth: 720, idealWidth: 920, minHeight: 460, idealHeight: 640)
        .shadowSheetStyle(.partial)
      #else
        .shadowSheetStyle(.full)
        .presentationSizing(.page)
      #endif
      .historyFailure(work)
      .modifier(HistoryDialogs(questions: $questions, restore: restore, delete: delete, saveName: saveName))
      .task(id: model.attempts) { await model.observe() }
      .task(id: model.previewRequest) { await model.loadDetail(model.previewRequest) }
      .task { await model.followPage() }
      .task(id: model.changesRequest) { await model.loadChanges(model.changesRequest) }
      .onChange(of: model.versions.map(\.id)) { model.settleSelection() }
      .onChange(of: isWide) { _, isWide in
        model.isWide = isWide == true
        model.settleSelection()
      }
  }

  @ViewBuilder
  private var content: some View {
    switch model.listing.state {
    case .loading:
      ShadowLoading(Text("Loading versions", tableName: "History"))
    case .failed(let failure):
      ShadowContentUnavailable(
        Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }, identifier: HistoryAccessibilityID.failed
      ) {
        Button {
          model.attempts += 1
        } label: {
          Text("Try Again", tableName: "History")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(HistoryAccessibilityID.tryAgain)
      }
    case .loaded(let listing):
      if listing.page == nil {
        ShadowContentUnavailable(
          Text("This page is gone", tableName: "History"), systemImage: "doc", message: Text("It was deleted for good, and its versions with it.", tableName: "History"),
          identifier: HistoryAccessibilityID.gone
        ) {}
      } else if model.versions.isEmpty {
        ShadowContentUnavailable(
          Text("No versions yet", tableName: "History"), systemImage: "clock.arrow.circlepath",
          message: Text("While you edit this page, a version is kept every ten minutes or so. You can also save one yourself.", tableName: "History"),
          identifier: HistoryAccessibilityID.empty
        ) {
          saveButton
        }
      } else if isWide == true {
        HStack(spacing: 0) {
          list(isWide: true).frame(width: 264)
          Rectangle().fill(ShadowColor.borderSubtle).frame(width: 1)
          preview(isWide: true).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else if isWide == false {
        list(isWide: false).navigationDestination(item: $model.selection) { _ in preview(isWide: false) }
      }
    }
  }

  private var saveButton: some View {
    Button {
      questions.name = ""
      questions.naming = .page
    } label: {
      Label(title: { Text("Save a Version…", tableName: "History") }, icon: { Image(systemName: "bookmark") })
    }
    .buttonStyle(.shadowBordered)
    .disabled(work.isBusy)
    .accessibilityIdentifier(HistoryAccessibilityID.save)
  }

  private func list(isWide: Bool) -> some View {
    VersionListView(model: model, isWide: isWide, today: services.day.today) { version in
      VersionMenu(version: version, actions: actions, canRestore: canRestore)
    } delete: {
      questions.deleting = $0
    }
    .safeAreaBar(edge: .bottom, spacing: 0) { saveButton.padding(Spacing.space3).frame(maxWidth: .infinity) }
  }

  @ViewBuilder
  private func preview(isWide: Bool) -> some View {
    if let version = model.selected {
      VersionPreview(model: model, version: version, isWide: isWide, today: services.day.today, actions: actions, canRestore: canRestore, isBusy: work.isBusy)
    } else {
      ShadowContentUnavailable(Text("Choose a version", tableName: "History"), systemImage: "clock.arrow.circlepath") {}
    }
  }

  private var canRestore: Bool { model.record?.isLocked == false }

  private var actions: VersionActions {
    VersionActions(
      restore: { questions.restoring = $0 }, copy: copy,
      name: { version in
        questions.name = version.name ?? ""
        questions.naming = .version(version)
      }, delete: { questions.deleting = $0 })
  }

  private func restore(_ version: VersionSummary) {
    work.run {
      let restoration = try await model.restore(version.id)
      if !work.hasGone { dismiss() }
      say(restoration)
    }
  }

  private func say(_ restoration: VersionRestoration) {
    guard let saved = restoration.saved else {
      window.say(LocalizedStringResource("The page already is as it was in this version", table: "History"), systemImage: "checkmark")
      return
    }
    let (window, model) = (window, model)
    let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "History"), identifier: HistoryAccessibilityID.undoRestore) {
      window.perform(HistoryErrors.headline) { _ = try await model.restore(saved) }
    }
    let message =
      restoration.missingFiles.isEmpty
      ? LocalizedStringResource("Version restored", table: "History")
      : LocalizedStringResource("Version restored. Some of its files are not on this device yet.", table: "History")
    window.say(message, systemImage: "clock.arrow.circlepath", action: undo)
  }

  private func copy(_ version: VersionSummary) {
    work.run {
      let copy = try await model.copy(version)
      if !work.hasGone {
        dismiss()
        navigator.open(.page(copy.page))
      }
      let (window, navigator, workspace) = (window, navigator, services.workspace)
      let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "History"), identifier: HistoryAccessibilityID.undoCopy) {
        if navigator.page == copy.page { navigator.goBack() }
        window.perform {
          _ = try await PageWrites(workspace).trash([copy.page])
          navigator.forget(copy.page)
        }
      }
      window.say(LocalizedStringResource("Version restored as a copy", table: "History"), systemImage: "doc.on.doc", action: undo)
    }
  }

  private func delete(_ version: VersionSummary) {
    work.run { try await model.delete(version.id) }
  }

  private func saveName(_ naming: HistoryQuestions.Naming, _ name: String) {
    work.run {
      switch naming {
      case .page: try await model.save(named: name)
      case .version(let version): try await model.name(version.id, name)
      }
    }
  }
}

private struct HistoryDialogs: ViewModifier {
  @Binding var questions: HistoryQuestions
  let restore: (VersionSummary) -> Void
  let delete: (VersionSummary) -> Void
  let saveName: (HistoryQuestions.Naming, String) -> Void

  func body(content: Content) -> some View {
    content
      .shadowAlert(
        Text("Restore this version?", tableName: "History"), isPresented: isPresented(\.restoring), presenting: questions.restoring
      ) { version in
        Button {
          restore(version)
        } label: {
          Text("Restore", tableName: "History")
        }
        .accessibilityIdentifier(HistoryAccessibilityID.restoreConfirm)
        cancel(HistoryAccessibilityID.restoreCancel)
      } message: { _ in
        Text("The page as it is now is kept as a version first, so nothing is lost.", tableName: "History")
      }
      .shadowAlert(
        Text("Delete this version?", tableName: "History"), isPresented: isPresented(\.deleting), presenting: questions.deleting
      ) { version in
        Button(role: .destructive) {
          delete(version)
        } label: {
          Text("Delete", tableName: "History")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(HistoryAccessibilityID.deleteConfirm)
        cancel(HistoryAccessibilityID.deleteCancel)
      } message: { _ in
        Text("It goes on every device and can’t be brought back. The page itself stays as it is.", tableName: "History")
      }
      .shadowAlert(Text("Name this version", tableName: "History"), isPresented: isPresented(\.naming), presenting: questions.naming) { naming in
        TextField(Text("Name", tableName: "History"), text: $questions.name).accessibilityIdentifier(HistoryAccessibilityID.nameField)
        Button {
          saveName(naming, questions.name)
        } label: {
          Text("Save", tableName: "History")
        }
        .shadowDialogDefaultAction()
        .disabled(questions.name.allSatisfy(\.isWhitespace))
        .accessibilityIdentifier(HistoryAccessibilityID.nameConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "History")
        }
        .accessibilityIdentifier(HistoryAccessibilityID.nameCancel)
      } message: { _ in
        Text("A version with a name is kept until you delete it.", tableName: "History")
      }
  }

  private func isPresented<Value>(_ question: WritableKeyPath<HistoryQuestions, Value?>) -> Binding<Bool> {
    Binding(get: { questions[keyPath: question] != nil }, set: { if !$0 { questions[keyPath: question] = nil } })
  }

  private func cancel(_ identifier: String) -> some View {
    Button(role: .cancel) {
    } label: {
      Text("Cancel", tableName: "History")
    }
    .shadowDialogCancelAction()
    .accessibilityIdentifier(identifier)
  }
}

/// What can be done with one version; the sheet asks first where something would be lost.
struct VersionActions {
  let restore: (VersionSummary) -> Void
  let copy: (VersionSummary) -> Void
  let name: (VersionSummary) -> Void
  let delete: (VersionSummary) -> Void
}

struct VersionMenu: View {
  let version: VersionSummary
  let actions: VersionActions
  let canRestore: Bool
  var includesRestore = true

  var body: some View {
    if includesRestore {
      Button {
        actions.restore(version)
      } label: {
        Label(title: { Text("Restore…", tableName: "History") }, icon: { Image(systemName: "clock.arrow.circlepath") })
      }
      .disabled(!canRestore)
      .accessibilityIdentifier(HistoryAccessibilityID.menuRestore)
    }
    Button {
      actions.copy(version)
    } label: {
      Label(title: { Text("Restore as a Copy", tableName: "History") }, icon: { Image(systemName: "doc.on.doc") })
    }
    .accessibilityIdentifier(HistoryAccessibilityID.menuCopy)
    Button {
      actions.name(version)
    } label: {
      Label(
        title: { version.name == nil ? Text("Name…", tableName: "History") : Text("Rename…", tableName: "History") }, icon: { Image(systemName: "bookmark") })
    }
    .accessibilityIdentifier(HistoryAccessibilityID.menuName)
    Divider()
    Button(role: .destructive) {
      actions.delete(version)
    } label: {
      Label(title: { Text("Delete…", tableName: "History") }, icon: { Image(systemName: "trash") })
    }
    .accessibilityIdentifier(HistoryAccessibilityID.menuDelete)
  }
}
