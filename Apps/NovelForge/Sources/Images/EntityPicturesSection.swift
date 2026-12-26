import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct EntityPicturesSection: View {
  let model: ImagesModel
  let entity: EntityRecord
  @State private var detail: ImageRecord?
  @State private var removal: ImageRemoval?

  private var isCharacter: Bool { entity.type == .known(.character) }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      Text(isCharacter ? "Portraits" : "Reference images", tableName: "Images").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        .accessibilityAddTraits(.isHeader)
      explanation.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      let pictures = model.list.pictures(of: entity.entity)
      if !pictures.isEmpty {
        ScrollView(.horizontal) {
          HStack(alignment: .top, spacing: Spacing.space3) { ForEach(pictures, id: \.image) { picture in item(picture) } }
        }
        .scrollIndicators(.hidden)
      }
      ImageAddMenu(
        slot: .entity(entity.entity), model: model, identifier: ImagesAccessibilityID.portraitAdd, photosIdentifier: ImagesAccessibilityID.portraitPhotos,
        filesIdentifier: ImagesAccessibilityID.portraitFiles
      ) {
        Text(isCharacter ? "Add Portrait" : "Add Image", tableName: "Images")
      }
    }
    .imageFailureAlert(model)
    .imageDetail($detail, model: model)
    .imageRemoval($removal, model: model)
  }

  private var explanation: Text {
    entity.wikiVisibility == .known(.hidden)
      ? Text("This entry is hidden from readers, so its images stay out of the reading copy.", tableName: "Images")
      : Text("Readers see these in the novel’s gallery, with the name, the captions and the Appearance text. Notes never leave the project.", tableName: "Images")
  }

  private func item(_ picture: ImageRecord) -> some View {
    Button {
      detail = picture
    } label: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        ImageThumbnail(url: model.urls[picture.image], side: 96, kind: .stored)
        ImageCaption(record: picture).frame(width: 96, alignment: .leading)
      }
    }
    .buttonStyle(.plain)
    .contextMenu {
      Button(role: .destructive) {
        Task { removal = await model.removal(of: picture) }
      } label: {
        Text("Remove Image…", tableName: "Images")
      }
      .accessibilityIdentifier(ImagesAccessibilityID.portraitRemove(picture.image))
      .shadowMenuContent()
    }
    .accessibilityIdentifier(ImagesAccessibilityID.portraitRow(picture.image))
  }
}
