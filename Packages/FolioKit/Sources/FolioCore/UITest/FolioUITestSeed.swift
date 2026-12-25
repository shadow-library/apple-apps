import Foundation
import ShadowCore
import ShadowStore

/// Everything a scenario writes.
struct UITestContent: Sendable {
  struct Version: Sendable {
    let id: VersionID
    let content: PageContent
    let reason: VersionReason
    var name: String?
    let keptAt: Date
  }

  var bundle: ContentBundle
  var settings: SettingsRecord
  var versions = [Version]()
  var conflicts = [ConflictRecord]()
}

/// Writes a scenario into a fresh workspace, through the same writers as everything else.
public struct FolioUITestSeed: Sendable {
  /// Stands in for the device in the texts' versions, so that they do not differ from one store to the next.
  private static let device = "uitest"

  let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// All records go in one write, so a seed that is cut short leaves none. A workspace that holds pages or settings already, a scenario's own included, is left as it
  /// is. `workspace` holds files, so it needs a store on disk.
  @concurrent
  public func seed(_ scenario: FolioUITestScenario) async throws(FolioError) {
    guard try await workspace.read(Self.isUntouched) else { return }
    let content: UITestContent
    switch scenario {
    case .onboarding, .empty: return
    case .workspace: content = UITestWorkspace.content(try await addFiles())
    case .large: content = UITestLargeWorkspace.content()
    case .uneven: content = UITestUnevenPage.content(try await addFiles())
    }
    let storage = SnapshotStorage(workspace: workspace, fetch: nil)
    var packed = [(version: UITestContent.Version, snapshot: PackedSnapshot)]()
    for version in content.versions { packed.append((version, try await storage.pack(PageSnapshot(version.content)))) }
    let versions = packed
    try await workspace.write { _, transaction in
      guard try Self.isUntouched(IndexReads(transaction)) else { return }
      try BundleWriter.write(content.bundle, at: Self.moment(FolioUITestScenario.now), in: &transaction)
      for (version, snapshot) in versions {
        let moment = Self.moment(version.keptAt, id: version.id.uuid)
        _ = try VersionWrites.keep(snapshot, reason: version.reason, name: version.name, at: moment, in: &transaction)
      }
      for conflict in content.conflicts { try conflict.create(in: &transaction) }
      try content.settings.create(in: &transaction)
    }
  }

  private static func isUntouched(_ reads: IndexReads) throws(FolioError) -> Bool {
    guard try reads.record(SettingsRecord.self, FolioKey.settings.ref) == nil else { return false }
    return try reads.pages(in: .workspace).isEmpty
  }

  /// `id` is what a write gets that asks for a new one. A bundle brings all of its own.
  private static func moment(_ now: Date, id: UUID? = nil) -> EditMoment {
    EditMoment(now: now, zone: FolioUITestScenario.timeZone, device: device) {
      guard let id else { preconditionFailure("Every id of a scenario derives from a name") }
      return id
    }
  }

  private func addFiles() async throws(FolioError) -> UITestFiles {
    UITestFiles(
      picture: try await workspace.addFile(UITestFiles.pictureData, name: "Garden.png", type: "public.png", size: UITestFiles.pictureSize),
      list: try await workspace.addFile(UITestFiles.listData, name: "Packing List.txt", type: "public.plain-text"))
  }
}

/// The files of the `workspace` and `uneven` scenarios, whose bytes never change.
struct UITestFiles: Sendable {
  static let pictureSize = (width: 240, height: 160)
  static let pictureData = UITestPicture(
    width: pictureSize.width, height: pictureSize.height, sky: .init(120, 168, 196), horizon: .init(246, 224, 186), land: .init(52, 78, 70)
  ).png
  static let listData = Data("Tickets\nRain jacket\nWalking shoes\nPhone charger\n".utf8)

  let picture: FileReference
  let list: FileReference
}
