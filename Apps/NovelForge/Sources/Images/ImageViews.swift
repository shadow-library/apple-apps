import NovelForgeCore
import PhotosUI
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

struct ImageThumbnail: View {
  let url: URL?
  let side: CGFloat
  @State private var image: CGImage?

  var body: some View {
    ZStack {
      ShadowColor.surfaceWell
      if let image {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else {
        Image(systemName: url == nil ? "icloud.and.arrow.down" : "photo").foregroundStyle(ShadowColor.textTertiary)
      }
    }
    .frame(width: side, height: side)
    .clipShape(RoundedRectangle(cornerRadius: Radius.lg))
    .task(id: url) {
      guard let url else {
        image = nil
        return
      }
      image = await ImageEncoder.thumbnail(of: url, maximumPixels: Int(side * 3))
    }
  }
}

struct ImageAddMenu<Label: View>: View {
  let slot: ImageSlot
  let model: ImagesModel
  let identifier: String
  let photosIdentifier: String
  let filesIdentifier: String
  @ViewBuilder let label: () -> Label
  @State private var picked: PhotosPickerItem?
  @State private var choosingFile = false

  var body: some View {
    Menu {
      PhotosPicker(selection: $picked, matching: .images) {
        Text("Choose from Photos…", tableName: "Images")
      }
      .accessibilityIdentifier(photosIdentifier)
      Button {
        choosingFile = true
      } label: {
        Text("Choose from Files…", tableName: "Images")
      }
      .accessibilityIdentifier(filesIdentifier)
    } label: {
      label()
    }
    .disabled(model.isWorking)
    .accessibilityIdentifier(identifier)
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      Task {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        await model.attach(data, in: slot)
      }
    }
    .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.image]) { result in
      guard case .success(let url) = result else { return }
      Task { await model.attach(contentsOf: url, in: slot) }
    }
  }
}

extension View {
  func imageFailureAlert(_ model: ImagesModel) -> some View {
    alert(
      Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.dismissFailure() } }), presenting: model.failure
    ) { _ in
      Button {
        model.dismissFailure()
      } label: {
        Text("OK", tableName: "Images")
      }
      .accessibilityIdentifier(ImagesAccessibilityID.alertOK)
    } message: { failure in
      if let detail = failure.detail { Text(verbatim: detail) }
    }
  }
}

struct NovelImagesCard: View {
  let model: ImagesModel
  let chapters: Int
  @State private var chapter = 1

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      Text("Images", tableName: "Images").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
      cover
      scenes
    }
    .padding(Spacing.space5)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ShadowColor.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.xl))
    .imageFailureAlert(model)
  }

  private var cover: some View {
    HStack(alignment: .top, spacing: Spacing.space4) {
      ImageThumbnail(url: model.list.cover.flatMap { model.urls[$0.image] }, side: 96).accessibilityIdentifier(ImagesAccessibilityID.cover)
      VStack(alignment: .leading, spacing: Spacing.space2) {
        Text("Cover", tableName: "Images").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
        Text("The first thing a reader sees. It goes into the reading copy and the project archive.", tableName: "Images")
          .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        HStack {
          ImageAddMenu(
            slot: .cover, model: model, identifier: ImagesAccessibilityID.coverAdd, photosIdentifier: ImagesAccessibilityID.coverPhotos,
            filesIdentifier: ImagesAccessibilityID.coverFiles
          ) {
            Text(model.list.cover == nil ? "Add Cover" : "Replace Cover", tableName: "Images")
          }
          if let cover = model.list.cover {
            Button(role: .destructive) {
              Task { await model.remove(cover) }
            } label: {
              Text("Remove Cover", tableName: "Images")
            }
            .accessibilityIdentifier(ImagesAccessibilityID.coverRemove)
          }
        }
      }
    }
  }

  private var scenes: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      Text("Scene images", tableName: "Images").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
      let scenes = model.list.images.filter { $0.role == .known(.scene) }
      ForEach(scenes, id: \.image) { scene in
        HStack(spacing: Spacing.space3) {
          ImageThumbnail(url: model.urls[scene.image], side: 56)
          Text("Chapter \(scene.chapter ?? 0)", tableName: "Images").shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
          Spacer()
          Button(role: .destructive) {
            Task { await model.remove(scene) }
          } label: {
            Label(title: { Text("Remove", tableName: "Images") }, icon: { Image(systemName: "trash") })
          }
          .labelStyle(.iconOnly)
          .accessibilityIdentifier(ImagesAccessibilityID.sceneRemove(scene.image))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(ImagesAccessibilityID.sceneRow(scene.image))
      }
      HStack {
        Stepper(value: $chapter, in: 1...max(chapters, 1)) {
          Text("Chapter \(chapter)", tableName: "Images")
        }
        .accessibilityIdentifier(ImagesAccessibilityID.sceneChapter)
        ImageAddMenu(
          slot: .scene(chapter: chapter), model: model, identifier: ImagesAccessibilityID.sceneAdd, photosIdentifier: ImagesAccessibilityID.scenePhotos,
          filesIdentifier: ImagesAccessibilityID.sceneFiles
        ) {
          Text("Add Scene Image", tableName: "Images")
        }
      }
    }
  }
}

struct PortraitsSection: View {
  let model: ImagesModel
  let entity: String

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      Text("Portraits", tableName: "Images").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
      let portraits = model.list.portraits(of: entity)
      ScrollView(.horizontal) {
        HStack(spacing: Spacing.space3) {
          ForEach(portraits, id: \.image) { portrait in
            ImageThumbnail(url: model.urls[portrait.image], side: 96)
              .contextMenu {
                Button(role: .destructive) {
                  Task { await model.remove(portrait) }
                } label: {
                  Text("Remove Portrait", tableName: "Images")
                }
                .accessibilityIdentifier(ImagesAccessibilityID.portraitRemove(portrait.image))
              }
              .accessibilityIdentifier(ImagesAccessibilityID.portraitRow(portrait.image))
          }
        }
      }
      .scrollIndicators(.hidden)
      ImageAddMenu(
        slot: .character(entity: entity), model: model, identifier: ImagesAccessibilityID.portraitAdd, photosIdentifier: ImagesAccessibilityID.portraitPhotos,
        filesIdentifier: ImagesAccessibilityID.portraitFiles
      ) {
        Text("Add Portrait", tableName: "Images")
      }
    }
    .imageFailureAlert(model)
  }
}
