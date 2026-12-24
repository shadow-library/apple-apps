import FolioCore

/// How far an import is, whichever part of the core is at work.
nonisolated struct ImportStep: Equatable, Sendable {
  enum Stage: Sendable {
    /// Files are looked at, or fetched from iCloud Drive.
    case opening
    /// A file of this app is read through before anything of it is believed.
    case checking
    case reading
    /// The workspace as it is goes into a backup.
    case safeguarding
    case attachments
    case pages
  }

  let stage: Stage
  /// Nil while nobody can say.
  var fraction: Double?

  init(_ stage: Stage, _ fraction: Double? = nil) {
    self.stage = stage
    self.fraction = fraction
  }

  init(_ progress: ImportProgress) {
    let stage: Stage =
      switch progress.stage {
      case .reading: .reading
      case .attachments: .attachments
      case .pages: .pages
      }
    self.init(stage, progress.fraction)
  }

  init(_ progress: BackupProgress) {
    let stage: Stage =
      switch progress.stage {
      case .checking: .checking
      case .records: .pages
      case .files: .attachments
      }
    self.init(stage, progress.fraction)
  }
}

typealias ImportStepHandler = @Sendable (ImportStep) -> Void
