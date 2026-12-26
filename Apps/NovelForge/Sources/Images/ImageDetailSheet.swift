import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct ImageCaption: View {
  let record: ImageRecord

  var body: some View {
    Group {
      if let caption = record.caption, !caption.isEmpty {
        Text(verbatim: caption).foregroundStyle(ShadowColor.textSecondary)
      } else {
        Text("No caption", tableName: "Images").foregroundStyle(ShadowColor.textTertiary)
      }
    }
    .shadowFont(.footnote)
    .lineLimit(2)
  }
}

struct ImageDetailSheet: View {
  let record: ImageRecord
  let model: ImagesModel
  @State private var caption: String
  @State private var removal: ImageRemoval?
  @Environment(\.dismiss) private var dismiss

  init(record: ImageRecord, model: ImagesModel) {
    self.record = record
    self.model = model
    _caption = State(initialValue: record.caption ?? "")
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        ProseImage(caption: "", url: model.urls[record.image])
        TextField(text: $caption, prompt: Text("Optional", tableName: "Images").shadowPrompt()) { Text("Caption", tableName: "Images") }
          .shadowField(identifier: ImagesAccessibilityID.detailCaption)
        Text("Readers see the caption under the image.", tableName: "Images").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        Button(role: .destructive) {
          Task { removal = await model.removal(of: record) }
        } label: {
          Text("Remove Image…", tableName: "Images")
        }
        .accessibilityIdentifier(ImagesAccessibilityID.detailRemove)
      }
      .shadowSheetGutter()
    }
    .shadowSheetHeader(
      Text("Image", tableName: "Images"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Images"), identifier: ImagesAccessibilityID.detailCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Save", tableName: "Images"), identifier: ImagesAccessibilityID.detailConfirm) {
        Task {
          await model.setCaption(caption, of: record)
          dismiss()
        }
      }
    )
    .shadowSheetStyle(.form)
    .imageRemoval($removal, model: model) { dismiss() }
  }
}

extension View {
  func imageDetail(_ record: Binding<ImageRecord?>, model: ImagesModel) -> some View {
    sheet(isPresented: Binding(get: { record.wrappedValue != nil }, set: { if !$0 { record.wrappedValue = nil } })) {
      if let shown = record.wrappedValue { ImageDetailSheet(record: shown, model: model) }
    }
  }
}
