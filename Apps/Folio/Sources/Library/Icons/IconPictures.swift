import PhotosUI
import ShadowAppShell
import SwiftUI
import UniformTypeIdentifiers

/// Pictures for an icon, from Photos or a file. They belong to whatever stays on screen while a panel is open: what is chosen there arrives after the picker may be gone.
@MainActor
@Observable
final class IconPictures {
  var isChoosingFile = false
  var isChoosingPhoto = false
  let work = SheetWork()
  @ObservationIgnored private var keep: ((IconPicture) async throws -> Void)?

  func choose(_ panel: ReferenceWritableKeyPath<IconPictures, Bool>, keep: @escaping (IconPicture) async throws -> Void) {
    self.keep = keep
    self[keyPath: panel] = true
  }

  func take(_ load: @escaping @MainActor () async throws -> IconPicture?) {
    guard let keep else { return }
    work.run { [work] in
      guard let picture = try await load() else {
        work.failure = PresentedError(headline: String(localized: "This picture can’t be read.", table: "Workspace"), detail: nil)
        return
      }
      try await keep(picture)
    }
  }
}

extension View {
  /// For what shows an icon picker in a popover: on the Mac it closes when a panel takes the keyboard, so the panels hang here.
  func iconPictures() -> some View {
    #if os(macOS)
      modifier(IconPicturesHost())
    #else
      self
    #endif
  }

  func iconPicturePanels(_ pictures: IconPictures) -> some View { modifier(IconPicturePanels(pictures: pictures)) }
}

#if os(macOS)
  private struct IconPicturesHost: ViewModifier {
    @State private var pictures = IconPictures()

    func body(content: Content) -> some View { content.environment(pictures).iconPicturePanels(pictures) }
  }
#endif

private struct IconPicturePanels: ViewModifier {
  @Bindable var pictures: IconPictures
  @State private var photo: PhotosPickerItem?

  func body(content: Content) -> some View {
    content
      .fileImporter(isPresented: $pictures.isChoosingFile, allowedContentTypes: [.image]) { result in
        guard case .success(let url) = result else { return }
        pictures.take { await IconPicture.shrunk(contentsOf: url) }
      }
      .photosPicker(isPresented: $pictures.isChoosingPhoto, selection: $photo, matching: .images)
      .onChange(of: photo) { _, item in
        guard let item else { return }
        photo = nil
        pictures.take {
          guard let data = try await item.loadTransferable(type: Data.self) else { return nil }
          return await IconPicture.shrunk(data)
        }
      }
      .failureAlert(pictures.work)
  }
}
