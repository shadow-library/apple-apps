import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct UpdateBanner: View {
  let novel: NovelID
  @Bindable var model: UpdatesModel

  var body: some View {
    if let item = model.item(novel), isShown(item) {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        HStack(alignment: .top, spacing: Spacing.space3) {
          Image(systemName: "sparkles").foregroundStyle(ShadowColor.accentText).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: Spacing.space05) {
            headline(item).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
            if let update = item.update {
              Text("\(UpdateStateText.changes(of: update).joined(separator: " · ")). Your place is kept.", tableName: "Updates")
                .shadowFont(.subheadline)
                .foregroundStyle(ShadowColor.textSecondary)
            }
          }
          Spacer(minLength: 0)
          if case .available = item.state, model.failures[novel] == nil, !model.isQueued(novel), model.activity(of: item) == nil {
            Button {
              model.update(item)
            } label: {
              Text("Update", tableName: "Updates")
            }
            .buttonStyle(.shadowFilled)
            .controlSize(.small)
            .accessibilityIdentifier(UpdatesAccessibilityID.bannerUpdate)
          }
        }
        if let activity = model.activity(of: item) { UpdateProgressBar(activity: activity, identifier: UpdatesAccessibilityID.bannerProgress) }
        if let failure = model.failures[novel], model.activity(of: item) == nil {
          HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
            failure.text.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).accessibilityIdentifier(UpdatesAccessibilityID.bannerFailure)
            Spacer(minLength: 0)
            Button {
              model.retry(novel)
            } label: {
              Text("Try Again", tableName: "Updates")
            }
            .buttonStyle(.shadowBordered)
            .controlSize(.small)
            .accessibilityIdentifier(UpdatesAccessibilityID.bannerRetry)
          }
        }
      }
      .padding(Spacing.space4)
      .background(ShadowColor.accentSoft, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(UpdatesAccessibilityID.banner)
    }
  }

  private func isShown(_ item: UpdatesListItem) -> Bool {
    if model.failures[novel] != nil || model.isQueued(novel) { return true }
    switch item.state {
    case .available, .updating: return true
    default: return false
    }
  }

  private func headline(_ item: UpdatesListItem) -> Text {
    if model.activity(of: item) != nil { return Text("Updating", tableName: "Updates") }
    if model.failures[novel] != nil { return Text("The update didn’t finish", tableName: "Updates") }
    return Text("An update is ready", tableName: "Updates")
  }
}

extension UpdatesModel {
  /// For `LibraryHooks.updates`; rebuild the hooks in a view body that reads the model, so the count follows it.
  func libraryHook(show: @escaping () -> Void) -> LibraryUpdatesHook {
    LibraryUpdatesHook(count: availableCount, show: show)
  }

  func banner(for novel: NovelID) -> AnyView {
    AnyView(UpdateBanner(novel: novel, model: self))
  }
}
