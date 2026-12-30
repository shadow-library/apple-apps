import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct NovelGalleryView: View {
  private static let columns = [GridItem(.adaptive(minimum: 140), spacing: Spacing.space3, alignment: .top)]

  let model: NovelPageModel
  @State private var opened: GalleryItem?
  @State private var zoomed: ZoomedImage?

  var body: some View {
    if let gallery = model.gallery, !gallery.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        ForEach(gallery.sections) { section in
          group(LibraryText.gallery(section.group)) {
            ForEach(section.items) { item in entryTile(item) }
          }
        }
        if !gallery.pictures.isEmpty {
          group(Text("Illustrations", tableName: "Library")) {
            ForEach(gallery.pictures, id: \.galleryKey) { image in pictureTile(image) }
          }
        }
        if gallery.laterCount > 0 { laterButton(gallery.laterCount) }
      }
      .sheet(item: $opened) { item in GalleryEntrySheet(item: item, content: model.context.content) }
      .zoomsImage($zoomed)
    } else {
      ShadowContentUnavailable(
        Text("No images", tableName: "Library"), systemImage: "photo.on.rectangle",
        message: Text("Covers, reference pictures and scenes the author added show up here.", tableName: "Library"),
        identifier: LibraryAccessibilityID.novelNoImages)
    }
  }

  private func group(_ title: Text, @ViewBuilder tiles: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ShadowSectionHeader(title)
      LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Spacing.space4, content: tiles)
    }
  }

  private func entryTile(_ item: GalleryItem) -> some View {
    Button {
      opened = item
    } label: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        if let picture = item.pictures.first { GalleryPictureView(image: picture.image, content: model.context.content) }
        Text(verbatim: item.name).shadowFont(.callout).foregroundStyle(ShadowColor.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
        if let role = item.role?.known { LibraryText.role(role).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary) }
        if item.pictures.count > 1 {
          Text("\(item.pictures.count) pictures", tableName: "Library").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(LibraryAccessibilityID.galleryRow(item.id))
  }

  private func pictureTile(_ image: BookImageRecord) -> some View {
    Button {
      Task { zoomed = await image.zoomed(in: model.context.content, caption: image.caption) }
    } label: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        GalleryPictureView(image: image, content: model.context.content)
        if let caption = image.caption {
          Text(verbatim: caption).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(2).multilineTextAlignment(.leading)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(label(of: image))
    .accessibilityIdentifier(LibraryAccessibilityID.imageRow(image.galleryKey))
  }

  private func label(of image: BookImageRecord) -> Text {
    if let caption = image.caption { return Text(verbatim: caption) }
    return image.role.known == .cover ? Text("Cover", tableName: "Library") : Text("Image", tableName: "Library")
  }

  private func laterButton(_ count: Int) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Button {
        model.showsLaterPictures = true
      } label: {
        Text("Show Later Chapters", tableName: "Library").frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget)
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(LibraryAccessibilityID.galleryShowLater)
      Text("\(count) more from chapters you haven’t reached.", tableName: "Library").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
    }
  }
}

private struct GalleryEntrySheet: View {
  let item: GalleryItem
  let content: ContentReads
  @State private var zoomed: ZoomedImage?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if let role = item.role?.known { LibraryText.role(role).shadowFont(.headline).foregroundStyle(ShadowColor.textSecondary) }
        if let description = item.description {
          Text(verbatim: description).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(LibraryAccessibilityID.galleryDescription)
        }
        ForEach(Array(item.pictures.enumerated()), id: \.offset) { index, picture in tile(picture, at: index) }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .shadowSheetHeader(
      Text(verbatim: item.name), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Close", tableName: "Library"), identifier: LibraryAccessibilityID.galleryClose) { dismiss() }
    )
    .zoomsImage($zoomed)
    #if os(macOS)
      .frame(minWidth: 480, minHeight: 520)
    #endif
  }

  private func tile(_ picture: GalleryItem.Picture, at index: Int) -> some View {
    Button {
      Task { zoomed = await picture.image.zoomed(in: content, caption: picture.caption ?? item.name) }
    } label: {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        GalleryPictureView(image: picture.image, content: content, isWhole: true)
        if let caption = picture.caption { Text(verbatim: caption).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(Text(verbatim: picture.caption ?? item.name))
    .accessibilityIdentifier(LibraryAccessibilityID.galleryPictureRow(index))
  }
}

struct GalleryPictureView: View {
  let image: BookImageRecord
  let content: ContentReads
  var isWhole = false
  @Environment(\.displayScale) private var displayScale
  @State private var bitmap: CGImage?

  var body: some View {
    picture
      .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .accessibilityHidden(true)
      .task(id: image.sha256) {
        guard let data = try? await content.data(of: image) else { return }
        bitmap = await CoverBitmapDecoder.downsample(data, toFill: CoverPixels(points: isWhole ? ShadowMetrics.readableWidth : 160, scale: displayScale))
      }
  }

  private var isPortrait: Bool { bitmap.map { $0.height > $0.width } ?? false }

  @ViewBuilder
  private var picture: some View {
    if isWhole, let bitmap {
      Image(decorative: bitmap, scale: displayScale).resizable().scaledToFit().frame(maxWidth: .infinity)
    } else {
      Color.clear
        .aspectRatio(1, contentMode: .fit)
        .overlay(alignment: isPortrait ? .top : .center) {
          if let bitmap {
            Image(decorative: bitmap, scale: displayScale).resizable().scaledToFill()
          } else {
            ShadowColor.surfaceWell
          }
        }
    }
  }
}

extension BookImageRecord {
  fileprivate var galleryKey: String { [role.rawValue, String(position), String(sha256.hex.prefix(12))].joined(separator: "-") }

  fileprivate func zoomed(in content: ContentReads, caption: String?) async -> ZoomedImage? {
    guard let data = try? await content.data(of: self), let image = PlatformImage(data: data) else { return nil }
    let label = caption ?? String(localized: "Image", table: "Library")
    return ZoomedImage(image: image, file: PictureFile(data: data, label: label), label: label)
  }
}
