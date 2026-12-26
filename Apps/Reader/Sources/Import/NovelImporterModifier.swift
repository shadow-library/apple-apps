import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

extension View {
  /// Attach once, at the window's root: it owns the file picker, the review sheet and the failure alert for every import, whichever screen started it.
  func novelImporter(_ model: NovelImportModel, imported: @escaping (NovelID) -> Void) -> some View {
    modifier(NovelImporter(model: model, imported: imported))
  }
}

private struct NovelImporter: ViewModifier {
  @Bindable var model: NovelImportModel
  let imported: (NovelID) -> Void

  func body(content: Content) -> some View {
    content
      .fileImporter(isPresented: $model.isChoosing, allowedContentTypes: [.readingCopy, .zip]) { result in
        guard case .success(let url) = result else { return }
        Task { await model.open(url: url) }
      }
      .overlay {
        if model.phase == .reading {
          ProgressView { Text("Reading the file…", tableName: "Import") }
            .padding(Spacing.space5)
            .background(ShadowColor.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            .accessibilityIdentifier(ImportAccessibilityID.reading)
        }
      }
      .sheet(item: Binding(get: { model.review }, set: { if $0 == nil { model.cancel() } })) { review in
        ImportReviewSheet(
          review: review, isApplying: model.phase == .applying(review),
          confirm: {
            Task {
              guard let novel = await model.confirm() else { return }
              imported(novel)
            }
          },
          cancel: { model.cancel() })
      }
      .shadowAlert(
        Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.dismissFailure() } }), presenting: model.failure
      ) { _ in
        Button {
          model.dismissFailure()
        } label: {
          Text("OK", tableName: "Import")
        }
        .accessibilityIdentifier(ImportAccessibilityID.failureOK)
      } message: { failure in
        if let detail = failure.detail { Text(verbatim: detail) }
      }
  }
}
