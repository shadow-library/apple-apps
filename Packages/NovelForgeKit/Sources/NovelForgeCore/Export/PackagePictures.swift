import Foundation
import ShadowReading
import ShadowText

/// The image files of a reading copy, each written once, and where the chapters' text finds them.
struct PackagePictures {
  private(set) var entries = [ZipEntry]()
  private var files = [String: Data]()
  private var placed = [String: (file: String, caption: String)]()

  func holds(_ name: String, _ image: ExportImage) -> Bool { files[Self.file(name, image)] == image.data }

  mutating func add(_ image: ExportImage, named name: String) -> String {
    let file = freeFile(name, image)
    if files.updateValue(image.data, forKey: file) == nil { entries.append(ZipEntry(name: file, data: image.data)) }
    if let key = image.key { placed[key] = (file, ImageMarkup.escaped(image.caption ?? "")) }
    return file
  }

  mutating func add(_ images: [ExportImage], folder: String, slug: String) -> [ReadingManifest.Picture] {
    var pictures = [ReadingManifest.Picture]()
    for (index, image) in images.enumerated() {
      let caption = image.caption?.jsTrim() ?? ""
      pictures.append(ReadingManifest.Picture(file: add(image, named: "images/\(folder)/\(slug)-\(index + 1)"), caption: caption.isEmpty ? nil : caption))
    }
    return pictures
  }

  /// An image this copy leaves out goes from the text with it.
  func placing(in markdown: String) -> String {
    ImageMarkup.rewriting(markdown) { image, caption in
      placed[image].map { ImageMarkup.markdown(caption: caption.jsTrim().isEmpty ? $0.caption : caption, target: $0.file) }
    }
  }

  /// Two entries whose keys make one slug still get a file each.
  private func freeFile(_ name: String, _ image: ExportImage) -> String {
    var file = Self.file(name, image)
    var suffix = 2
    while let held = files[file], held != image.data {
      file = Self.file("\(name)-\(suffix)", image)
      suffix += 1
    }
    return file
  }

  private static func file(_ name: String, _ image: ExportImage) -> String { "\(name).\(image.contentType.fileExtension)" }
}
