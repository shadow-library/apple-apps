import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A built-in template as the page it makes, before it is added.
struct GalleryPreviewSheet: View {
  let template: GalleryTemplate
  let onAdd: () -> Void
  @Environment(FolioServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @State private var shown: Shown?

  private struct Shown {
    let content: TemplateContent
    let answers: FormAnswers
    let context: TemplateContext
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        Text(verbatim: template.summary).shadowFont(.body).foregroundStyle(ShadowColor.textSecondary)
        if template.repeatsByItself { RepeatsByItselfNote(identifier: TemplatesAccessibilityID.galleryRepeats) }
        if let shown {
          if !shown.content.template.form.isEmpty { asks(shown.content.template.form) }
          TemplatePreview(content: shown.content, answers: shown.answers, context: shown.context)
        } else {
          ShadowLoading(Text("Loading the template", tableName: "Templates"), extent: .section)
        }
      }
      .padding(Spacing.space5)
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .frame(maxWidth: .infinity)
    }
    #if os(macOS)
      .frame(minWidth: 520, idealWidth: 640, minHeight: 420, idealHeight: 600)
    #endif
    .shadowSheetHeader(
      Text(verbatim: template.name), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Close", tableName: "Templates"), identifier: TemplatesAccessibilityID.galleryClose) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Add Template", tableName: "Templates"), systemImage: "plus", identifier: TemplatesAccessibilityID.galleryConfirm) {
        dismiss()
        onAdd()
      }
    )
    .shadowSheetStyle(.form)
    .task {
      let context = TemplateContext(at: services.workspace.moment(), language: .device)
      let content = TemplateGallery.content(of: template, on: context.day)
      shown = Shown(content: content, answers: SampleAnswers.make(for: content.template.form, named: template.name, in: context), context: context)
    }
  }

  private func asks(_ form: [FormField]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text("It asks first", tableName: "Templates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
      ForEach(form) { field in
        Label(title: { Text(verbatim: field.label) }, icon: { Image(systemName: field.type.systemImage) }).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }
}

/// Said before a template is added that starts making pages at once.
struct RepeatsByItselfNote: View {
  let identifier: String

  var body: some View {
    ShadowCallout(
      Text("It makes a page every day", tableName: "Templates"),
      message: Text("It adds a Journal folder and puts a page in it each day, starting today. You can change or stop this in the template.", tableName: "Templates"),
      systemImage: "repeat", identifier: identifier
    ) {
      EmptyView()
    }
  }
}
