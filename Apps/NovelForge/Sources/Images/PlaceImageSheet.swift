import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct PlaceImageSheet: View {
  let model: ImagesModel
  let chapter: Int
  let placed: Set<String>
  let onPlace: (ImageRecord) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        Text("Pick an image to place where you are writing. One you don’t place is shown at the start of the chapter.", tableName: "Images")
          .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        ForEach(model.list.scenes(of: chapter), id: \.image) { scene in row(scene) }
        ImageAddMenu(
          slot: .scene(chapter: chapter), model: model, identifier: ImagesAccessibilityID.placeAdd, photosIdentifier: ImagesAccessibilityID.placePhotos,
          filesIdentifier: ImagesAccessibilityID.placeFiles
        ) {
          Text("Add Scene Image", tableName: "Images")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .shadowSheetGutter()
    }
    .shadowSheetHeader(
      Text("Place an Image", tableName: "Images"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Images"), identifier: ImagesAccessibilityID.placeCancel) { dismiss() }
    )
    .shadowSheetStyle(.form)
    .imageFailureAlert(model)
  }

  private func row(_ scene: ImageRecord) -> some View {
    Button {
      onPlace(scene)
      dismiss()
    } label: {
      HStack(spacing: Spacing.space3) {
        ImageThumbnail(url: model.urls[scene.image], side: 72, kind: .stored)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          ImageCaption(record: scene)
          if placed.contains(scene.image) { ShadowBadge(Text("In the text", tableName: "Images")) }
        }
        Spacer()
        Image(systemName: "text.insert").foregroundStyle(ShadowColor.accentText)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(ImagesAccessibilityID.placeRow(scene.image))
  }
}
