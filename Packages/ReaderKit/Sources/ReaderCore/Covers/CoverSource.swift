public enum CoverSource<Image: Hashable & Sendable>: Hashable, Sendable {
  case supplied(Image)
  case catalogThumbnail(Image)
  case generated(GenericCoverSpec)

  public static func resolve(supplied: Image?, catalogThumbnail: Image?, generated: GenericCoverSpec) -> CoverSource {
    if let supplied { return .supplied(supplied) }
    if let catalogThumbnail { return .catalogThumbnail(catalogThumbnail) }
    return .generated(generated)
  }
}
