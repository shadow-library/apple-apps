import Foundation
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
    modifier(BackupPicker(isPresented: isPresented, onPick: onPick, onFailure: onFailure))
  }

  /// `onFinish` is called once a backup was restored and its sheet has closed.
  func restoresBackup(_ backup: Binding<PickedBackup?>, onFinish: @escaping () -> Void = {}) -> some View {
    sheet(item: backup) { picked in RestoreSheet(file: picked.file, onFinish: onFinish).shadowTheme() }
  }
}

private struct BackupPicker: ViewModifier {
  @Binding var isPresented: Bool
  let onPick: (PickedBackup) -> Void
  let onFailure: (PresentedError) -> Void

  func body(content: Content) -> some View {
    #if DEBUG
      if FolioUITestMode.current != nil {
        content.onChange(of: isPresented) { _, isAsked in
          guard isAsked else { return }
          isPresented = false
          take(FolioUITestBackupFile.picked())
        }
      } else {
        picker(content)
      }
    #else
      picker(content)
    #endif
  }

  private func picker(_ content: Content) -> some View {
    content.fileImporter(isPresented: $isPresented, allowedContentTypes: [FinishedFileTypes.Backup.contentType, .zip], onCompletion: take)
  }

  private func take(_ picked: Result<URL, any Error>) {
    switch picked {
    case .success(let file): onPick(PickedBackup(file: file))
    case .failure(let error):
      if (error as? CocoaError)?.code != .userCancelled { onFailure(TransferErrors.presented(PickedFileError.unavailable, during: .restoring)) }
    }
  }
}
