import NovelForgeCore
import PhotosUI
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

struct ImageThumbnail: View {
  enum Kind {
    case stored
    case empty
  }

  let url: URL?
  let side: CGFloat
  let kind: Kind
  @State private var image: CGImage?

  var body: some View {
    ZStack {
      ShadowColor.surfaceWell
      if let image {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else {
        Image(systemName: isElsewhere ? "icloud.and.arrow.down" : "photo").foregroundStyle(ShadowColor.textTertiary)
      }
    }
    .frame(width: side, height: side)
    .clipShape(RoundedRectangle(cornerRadius: Radius.lg))
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isImage)
    .accessibilityLabel(label)
    .task(id: url) {
      guard let url else {
        image = nil
        return
      }
      image = await ImageEncoder.thumbnail(of: url, maximumPixels: Int(side * 3))
    }
  }
}

extension ImageThumbnail {
  private var isElsewhere: Bool { kind == .stored && url == nil }

  private var label: Text {
    if kind == .empty { return Text("No image yet", tableName: "Images") }
    return isElsewhere ? Text("This image isn’t on this device", tableName: "Images") : Text("Image", tableName: "Images")
  }
}

/// The photo picker hangs on the menu, not inside it: one inside goes away with the menu's items before it can open.
struct ImageAddMenu<Label: View>: View {
  let slot: ImageSlot
  let model: ImagesModel
  let identifier: String
  let photosIdentifier: String
  let filesIdentifier: String
  @ViewBuilder let label: () -> Label
  @State private var picked: PhotosPickerItem?
  @State private var choosingPhoto = false
  @State private var choosingFile = false

  var body: some View {
    Menu {
      Button {
        choosingPhoto = true
      } label: {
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
    .photosPicker(isPresented: $choosingPhoto, selection: $picked, matching: .images)
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      Task {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return model.refuse(.unreadable) }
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
    shadowAlert(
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
  @State private var detail: ImageRecord?
  @State private var removal: ImageRemoval?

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
    .imageDetail($detail, model: model)
    .imageRemoval($removal, model: model)
  }

  private var cover: some View {
    HStack(alignment: .top, spacing: Spacing.space4) {
      ImageThumbnail(url: model.list.cover.flatMap { model.urls[$0.image] }, side: 96, kind: model.list.cover == nil ? .empty : .stored)
        .accessibilityIdentifier(ImagesAccessibilityID.cover)
      VStack(alignment: .leading, spacing: Spacing.space2) {
        Text("Cover", tableName: "Images").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
        Text("The first thing a reader sees. It goes into the reading copy and the project archive.", tableName: "Images")
          .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        ShadowButtonRow {
          ImageAddMenu(
            slot: .cover, model: model, identifier: ImagesAccessibilityID.coverAdd, photosIdentifier: ImagesAccessibilityID.coverPhotos,
            filesIdentifier: ImagesAccessibilityID.coverFiles
          ) {
            Text(model.list.cover == nil ? "Add Cover" : "Replace Cover", tableName: "Images")
          }
          if let cover = model.list.cover {
            Button(role: .destructive) {
              Task { removal = await model.removal(of: cover) }
            } label: {
              Text("Remove Cover…", tableName: "Images")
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
          Button {
            detail = scene
          } label: {
            HStack(spacing: Spacing.space3) {
              ImageThumbnail(url: model.urls[scene.image], side: 56, kind: .stored)
              VStack(alignment: .leading, spacing: Spacing.space1) {
                Text("Chapter \(scene.chapter ?? 0)", tableName: "Images").shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
                ImageCaption(record: scene)
              }
              Spacer()
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier(ImagesAccessibilityID.sceneOpen(scene.image))
          Button(role: .destructive) {
            Task { removal = await model.removal(of: scene) }
          } label: {
            Label(title: { Text("Remove", tableName: "Images") }, icon: { Image(systemName: "trash") })
              .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
              .contentShape(Rectangle())
          }
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .accessibilityIdentifier(ImagesAccessibilityID.sceneRemove(scene.image))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(ImagesAccessibilityID.sceneRow(scene.image))
      }
      VStack(alignment: .leading, spacing: Spacing.space2) {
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
