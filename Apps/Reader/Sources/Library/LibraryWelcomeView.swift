import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

enum LibraryLocation: Equatable {
  case synced
  case thisDevice
}

/// This device's first run: what Shadow Reader does, then where the library lives.
struct LibraryWelcomeView: View {
  let isICloudAvailable: Bool
  let choose: (LibraryLocation) -> Void
  @State private var introduced = false
  @State private var selection: LibraryLocation?

  var body: some View {
    if introduced {
      locationChoice
    } else {
      introduction
    }
  }

  private var introduction: some View {
    ShadowWelcome(
      mark: Image("AppMark"), title: Text("Welcome to Shadow Reader", tableName: "Library"),
      features: [
        ShadowWelcomeFeature(
          id: "library", systemImage: "books.vertical", title: Text("Your library, your shelves", tableName: "Library"),
          message: Text("Import a reading copy from Novel Forge or download novels from a catalog, then sort them into shelves.", tableName: "Library")),
        ShadowWelcomeFeature(
          id: "reading", systemImage: "textformat.size", title: Text("Read your way", tableName: "Library"),
          message: Text("Turn pages or scroll, choose a theme, font and spacing, and bookmark a passage with a note.", tableName: "Library")),
        ShadowWelcomeFeature(
          id: "updates", systemImage: "bell.badge", title: Text("Never miss a chapter", tableName: "Library"),
          message: Text("Follow a novel, and its new and revised chapters come to you.", tableName: "Library")),
      ],
      note: Text("No account, no ads and no tracking.", tableName: "Library"), identifier: LibraryAccessibilityID.welcomeTitle
    ) {
      Button {
        introduced = true
      } label: {
        Text("Get Started", tableName: "Library").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowFilled)
      .accessibilityIdentifier(LibraryAccessibilityID.welcomeStart)
    }
  }

  private var locationChoice: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space6) {
        VStack(alignment: .leading, spacing: Spacing.space2) {
          Image(systemName: "books.vertical")
            .shadowFont(.largeTitle)
            .foregroundStyle(ShadowColor.accentText)
            .accessibilityHidden(true)
          Text("Where your library lives", tableName: "Library")
            .shadowFont(.largeTitle)
            .foregroundStyle(ShadowColor.textPrimary)
            .accessibilityAddTraits(.isHeader)
          Text("Your library keeps your novels, your place in each one, bookmarks and shelves.", tableName: "Library")
            .shadowFont(.body)
            .foregroundStyle(ShadowColor.textSecondary)
        }
        VStack(spacing: Spacing.space3) {
          option(
            .synced, title: Text("iCloud", tableName: "Library"), systemImage: "icloud",
            message: isICloudAvailable
              ? Text(
                "Your place, bookmarks and shelves follow you to your other devices. Each device downloads the novels it needs, and a novel imported from a file is imported again on each device.",
                tableName: "Library")
              : Text("Sign in to iCloud in Settings to use it. You can switch later.", tableName: "Library"),
            isAvailable: isICloudAvailable, identifier: LibraryAccessibilityID.welcomeICloud
          )
          option(
            .thisDevice, title: Text("This Device Only", tableName: "Library"), systemImage: "iphone",
            message: Text("Your library stays on this device. Catalogs you add are still contacted. You can turn on sync later.", tableName: "Library"),
            identifier: LibraryAccessibilityID.welcomeDevice
          )
        }
        Button {
          guard let selection else { return }
          choose(selection)
        } label: {
          Text("Continue", tableName: "Library").frame(maxWidth: .infinity, minHeight: ShadowMetrics.controlTouchLg - Spacing.space4)
        }
        .buttonStyle(.shadowFilled)
        .controlSize(.large)
        .disabled(selection == nil)
        .accessibilityIdentifier(LibraryAccessibilityID.welcomeContinue)
        .shadowActionWidth()
        .frame(maxWidth: .infinity)
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .fillingSurface()
    .onChange(of: isICloudAvailable, initial: true) { _, isAvailable in
      if !isAvailable, selection == .synced { selection = nil }
    }
  }

  private func option(_ location: LibraryLocation, title: Text, systemImage: String, message: Text, isAvailable: Bool = true, identifier: String) -> some View {
    Button {
      selection = location
    } label: {
      HStack(alignment: .top, spacing: Spacing.space3) {
        Image(systemName: systemImage)
          .shadowFont(.title3)
          .foregroundStyle(ShadowColor.accentText)
          .frame(width: ShadowMetrics.tapTarget)
          .opacity(isAvailable ? 1 : ShadowOpacity.disabled)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).opacity(isAvailable ? 1 : ShadowOpacity.disabled)
          message.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Image(systemName: selection == location ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(selection == location ? ShadowColor.accentText : ShadowColor.textTertiary)
          .opacity(isAvailable ? 1 : ShadowOpacity.disabled)
          .accessibilityHidden(true)
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(LocationOptionStyle())
    .disabled(!isAvailable)
    .shadowCard()
    .accessibilityAddTraits(selection == location ? .isSelected : [])
    .accessibilityIdentifier(identifier)
  }
}

/// The plain style dims all of a disabled button, and here the message says what to do about it.
private struct LocationOptionStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
  }
}
