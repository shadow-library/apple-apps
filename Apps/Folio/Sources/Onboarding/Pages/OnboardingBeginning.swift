import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// How an empty workspace begins. Whatever is chosen happens once: the core adds the starter pages at most once, and restores a backup exactly only into a workspace that
/// never held anything.
struct OnboardingBeginning: View {
  let model: OnboardingModel
  let services: FolioServices
  let window: FolioWindowModel
  @State private var isPickingBackup = false
  @State private var backup: PickedBackup?

  var body: some View {
    OnboardingPage(
      systemImage: "square.and.pencil", title: Text("How do you want to begin?", tableName: "Onboarding"),
      message: Text("Your workspace is empty. Everything here can also be done later.", tableName: "Onboarding"), identifier: OnboardingAccessibilityID.beginningTitle
    ) {
      VStack(spacing: Spacing.space3) {
        if let failure = model.failure {
          ShadowCallout(
            Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: OnboardingAccessibilityID.beginningFailure)
        }
        choice(
          Text("Starter Pages", tableName: "Onboarding"),
          Text("A page that shows what pages can do, a small list of tasks and a template. Delete them whenever you like.", tableName: "Onboarding"), "sparkles.rectangle.stack",
          OnboardingAccessibilityID.beginningStarter
        ) { await model.addStarterPages() }
        choice(
          Text("Start Empty", tableName: "Onboarding"), Text("Nothing is added. The first page is yours.", tableName: "Onboarding"), "doc",
          OnboardingAccessibilityID.beginningEmpty
        ) { await model.beginEmpty() }
        choice(
          Text("Import…", tableName: "Onboarding"), Text("Bring pages from Markdown, HTML, CSV or text files, a folder or a zip file.", tableName: "Onboarding"),
          "square.and.arrow.down", OnboardingAccessibilityID.beginningImport
        ) { if await model.mayAdd() { window.navigator.sheet = .importFiles([]) } }
        choice(
          Text("Restore a Backup…", tableName: "Onboarding"), Text("Open a Shadow Folio backup. Your workspace becomes what it was then.", tableName: "Onboarding"),
          "clock.arrow.circlepath", OnboardingAccessibilityID.beginningRestore
        ) { if await model.mayAdd() { isPickingBackup = true } }
      }
    } actions: {
      if model.isWorking { ShadowLoading(Text("Getting your workspace ready", tableName: "Onboarding"), extent: .inline) }
      Button {
        model.backToStorage()
      } label: {
        Text("Back", tableName: "Onboarding").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(OnboardingAccessibilityID.beginningBack)
    }
    .disabled(model.isWorking)
    .picksBackup(isPresented: $isPickingBackup) {
      backup = $0
    } onFailure: {
      window.failure = $0
    }
    .restoresBackup($backup) { Task { await model.restored() } }
    .onChange(of: isCovered, initial: true) { _, isCovered in model.cover(window, isCovered) }
    .onDisappear { model.cover(window, false) }
    // An import that has ended, and pages a storage brings, are found here; a sheet that is still open, in whichever window, is never taken away.
    .task(id: Watched(pages: services.library.tree?.count ?? 0, isCovered: model.isCovered)) {
      if services.library.tree?.isEmpty == false { await model.pagesMayHaveCome() }
    }
  }

  private var isCovered: Bool { window.navigator.sheet != nil || backup != nil || isPickingBackup }

  private struct Watched: Hashable {
    let pages: Int
    let isCovered: Bool
  }

  private func choice(_ title: Text, _ message: Text, _ systemImage: String, _ identifier: String, act: @escaping () async -> Void) -> some View {
    Button {
      Task { await act() }
    } label: {
      HStack(spacing: Spacing.space4) {
        Image(systemName: systemImage)
          .shadowFont(.title2)
          .foregroundStyle(ShadowColor.accentText)
          .frame(width: ShadowMetrics.tapTarget)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          message.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .buttonStyle(.shadowCard)
    .accessibilityIdentifier(identifier)
  }
}
