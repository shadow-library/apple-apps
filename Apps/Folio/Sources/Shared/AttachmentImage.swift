import CoreGraphics
import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A picture from an attachment, loaded at the size it is shown in. While it is on its way there is a quiet field in its place, and when it cannot be had the
/// reason and a way to try again.
struct AttachmentImage: View {
  let file: FileReference
  /// The longest side it is shown at, in points.
  let side: CGFloat
  var fill = false
  @Environment(FolioServices.self) private var services
  @Environment(\.displayScale) private var scale
  @State private var image: CGImage?
  @State private var failure: AttachmentError?
  @State private var attempt = 0

  var body: some View {
    Group {
      if let image = image ?? services.attachments.cachedPicture(file, longestSide: pixels) {
        Image(decorative: image, scale: scale).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
      } else if let failure {
        if side >= Self.smallestWithWords { unavailable(failure) } else { Image(systemName: "photo").foregroundStyle(ShadowColor.textTertiary) }
      } else {
        ShadowColor.surfaceWell
      }
    }
    .task(id: LoadKey(file: file, pixels: pixels, attempt: attempt)) { await load() }
  }

  private var pixels: Int { AttachmentStore.side(for: side, scale: scale) }

  private func unavailable(_ failure: AttachmentError) -> some View {
    VStack(spacing: Spacing.space2) {
      Image(systemName: failure.systemImage).imageScale(.large)
      Text(failure.message).shadowFont(.footnote).multilineTextAlignment(.center)
      Button {
        self.failure = nil
        attempt += 1
      } label: {
        Text("Try Again", tableName: "Shared")
      }
      .accessibilityIdentifier(SharedAccessibilityID.imageTryAgain)
    }
    .foregroundStyle(ShadowColor.textSecondary)
    .padding(Spacing.space4)
    .frame(maxWidth: .infinity, minHeight: Self.smallestWithWords)
    .background(ShadowColor.surfaceWell)
  }

  private func load() async {
    do {
      image = try await services.attachments.picture(file, longestSide: pixels)
      failure = nil
    } catch is CancellationError {
      return
    } catch {
      image = nil
      failure = error as? AttachmentError ?? .unreadable
    }
  }

  private static let smallestWithWords: CGFloat = 120

  private struct LoadKey: Equatable {
    let file: FileReference
    let pixels: Int
    let attempt: Int
  }
}

extension AttachmentError {
  var message: LocalizedStringResource {
    switch self {
    case .syncOff: LocalizedStringResource("This file is not on this device, and sync is off.", table: "Shared")
    case .syncUnavailable: LocalizedStringResource("This file is not on this device yet, and your storage cannot be reached.", table: "Shared")
    case .missing: LocalizedStringResource("This file has not been uploaded by the device that added it.", table: "Shared")
    case .unreadable: LocalizedStringResource("This file cannot be read.", table: "Shared")
    }
  }

  var systemImage: String {
    switch self {
    case .syncOff, .syncUnavailable: "icloud.slash"
    case .missing: "icloud.and.arrow.down"
    case .unreadable: "exclamationmark.triangle"
    }
  }
}
