import Foundation

nonisolated enum ImagesAccessibilityID {
  static let coverAdd = "novelforge.images.overview.cover-add"
  static let coverPhotos = "novelforge.images.overview.cover-photos"
  static let coverFiles = "novelforge.images.overview.cover-files"
  static let coverRemove = "novelforge.images.overview.cover-remove"
  static let cover = "novelforge.images.overview.cover"
  static let sceneAdd = "novelforge.images.overview.scene-add"
  static let scenePhotos = "novelforge.images.overview.scene-photos"
  static let sceneFiles = "novelforge.images.overview.scene-files"
  static let sceneChapter = "novelforge.images.overview.scene-chapter"
  static let portraitAdd = "novelforge.images.entity.portrait-add"
  static let portraitPhotos = "novelforge.images.entity.portrait-photos"
  static let portraitFiles = "novelforge.images.entity.portrait-files"
  static let detailCaption = "novelforge.images.detail.caption"
  static let detailCancel = "novelforge.images.detail.cancel"
  static let detailConfirm = "novelforge.images.detail.confirm"
  static let detailRemove = "novelforge.images.detail.remove"
  static let placeAdd = "novelforge.images.place.add"
  static let placePhotos = "novelforge.images.place.photos"
  static let placeFiles = "novelforge.images.place.files"
  static let placeCancel = "novelforge.images.place.cancel"
  static let alertOK = "novelforge.images.alert.ok"
  static let removeConfirm = "novelforge.images.remove.confirm"
  static let removeCancel = "novelforge.images.remove.cancel"

  static func sceneRow(_ image: String) -> String { "novelforge.images.overview.scene.row.\(image)" }
  static func sceneRemove(_ image: String) -> String { "novelforge.images.overview.scene.row.\(image).remove" }
  static func sceneOpen(_ image: String) -> String { "novelforge.images.overview.scene.row.\(image).open" }
  static func portraitRow(_ image: String) -> String { "novelforge.images.entity.portrait.row.\(image)" }
  static func portraitRemove(_ image: String) -> String { "novelforge.images.entity.portrait.row.\(image).remove" }

  static func placeRow(_ image: String) -> String { "novelforge.images.place.image.row.\(image)" }

  static let fixed: [String] = [
    coverAdd, coverPhotos, coverFiles, coverRemove, cover, sceneAdd, scenePhotos, sceneFiles, sceneChapter, portraitAdd, portraitPhotos, portraitFiles, detailCaption,
    detailCancel, detailConfirm, detailRemove, placeAdd, placePhotos, placeFiles, placeCancel, alertOK, removeConfirm, removeCancel,
  ]
}
