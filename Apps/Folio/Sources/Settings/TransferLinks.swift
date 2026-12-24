import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// A backup the owner picked, on its way to the sheet that restores it.
struct PickedBackup: Identifiable {
  let id = UUID()
  let file: URL
}

extension View {
  func picksBackup(isPresented: Binding<Bool>, onPick: @escaping (PickedBackup) -> Void, onFailure: @escaping (PresentedError) -> Void) -> some View {
    fileImporter(isPresented: isPresented, allowedContentTypes: [UTType(exportedAs: BackupExporter.typeIdentifier), .zip]) { result in
      switch result {
      case .success(let file): onPick(PickedBackup(file: file))
      case .failure(let error): onFailure(FolioErrors.presented(error))
      }
    }
  }

  /// `onFinish` is called once a backup was restored and its sheet has closed.
  func restoresBackup(_ backup: Binding<PickedBackup?>, onFinish: @escaping () -> Void = {}) -> some View {
    sheet(item: backup) { picked in RestoreSheet(file: picked.file, onFinish: onFinish).shadowTheme() }
  }
}
