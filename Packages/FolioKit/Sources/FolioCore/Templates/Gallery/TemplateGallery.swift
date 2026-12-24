import Foundation
import ShadowCore
import ShadowStore

/// The built-in templates. They are code, not records: one enters the workspace only when the owner picks it, as an ordinary template that can be changed. Their
/// texts are the plain American English of `GalleryTemplate.swift`.
public enum TemplateGallery {
  /// Adds a copy to the workspace, at the end of the owner's templates. Adding one twice makes two.
  @discardableResult
  public static func add(_ template: GalleryTemplate, to workspace: FolioWorkspace) async throws(FolioError) -> TemplateRecord {
    try await workspace.write { moment, transaction in
      try add(template, at: moment, in: &transaction) { moment.newUUID() }
    }
  }

  /// The template as it would be added, for `TemplateInspector` and for a preview with `TemplateEngine.instantiate`.
  public static func content(of template: GalleryTemplate, on day: CivilDate) -> TemplateContent {
    var count = 0
    var builder = TemplateBuilder(at: 0) {
      count += 1
      return derivedID("\(FolioCore.identifier).gallery-preview", "\(template.rawValue)|\(count)")
    }
    let record = template.build(with: &builder, on: day)
    let besides = Set(builder.bundle.roots)
    return TemplateContent(
      record, bundle: ContentBundle(roots: [record.root], pages: builder.bundle.pages.filter { !besides.contains($0.key) }, templates: builder.bundle.templates))
  }

  static func add(_ template: GalleryTemplate, at moment: EditMoment, in transaction: inout WriteTransaction, _ makeID: @escaping () -> UUID) throws(FolioError) -> TemplateRecord {
    var builder = TemplateBuilder(at: moment.millis, makeID)
    var record = template.build(with: &builder, on: moment.today)
    let reads = IndexReads(transaction)
    record.rank = try TemplateWrites.lastRank(for: nil, reads)
    // A page beside the template, such as the folder a journal goes to, joins the end of the workspace.
    var bundle = builder.bundle
    for id in bundle.roots {
      guard let rank = Rank.between(try reads.pages(in: .workspace).last?.place.rank, nil) else { throw FolioError(.invalidRecord, "The workspace has no room for more pages.") }
      bundle.pages[id]?.page.place = PagePlace(.workspace, rank: rank)
    }
    return try TemplateWrites.write(record, bundle, at: moment, in: &transaction)
  }
}
