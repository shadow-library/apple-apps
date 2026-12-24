import CoreGraphics
import FolioCore
import Foundation

/// What a mention shows today, which can be another title than the one it was written with.
nonisolated struct MentionLook: Hashable {
  enum Icon: Hashable {
    case emoji(String)
    case symbol(String, FolioColor?)
    case picture(MentionPicture)
  }

  /// A page in the trash is quiet, and one that is gone quieter.
  enum Standing: Hashable {
    case live, trashed, absent
  }

  var title: String
  var icon: Icon?
  var standing = Standing.live
}

/// A decoded picture, equal to another only when it is the same one.
nonisolated struct MentionPicture: Hashable, Sendable {
  let image: CGImage

  static func == (one: MentionPicture, other: MentionPicture) -> Bool { one.image === other.image }
  func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(image)) }
}
