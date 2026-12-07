import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

enum LibraryLocation: Equatable {
  case synced
  case thisDevice
}

struct LibraryWelcomeView: View {
  let isICloudAvailable: Bool
  let choose: (LibraryLocation) -> Void
  @State private var selection: LibraryLocation?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space6) {
        VStack(alignment: .leading, spacing: Spacing.space2) {
          Image(systemName: "books.vertical")
            .shadowFont(.largeTitle)
            .foregroundStyle(ShadowColor.accentText)
            .accessibilityHidden(true)
          Text("Welcome to Shadow Reader", tableName: "Library")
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
            identifier: LibraryAccessibilityID.welcomeICloud
          )
          .disabled(!isICloudAvailable)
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

  private func option(_ location: LibraryLocation, title: Text, systemImage: String, message: Text, identifier: String) -> some View {
    Button {
      selection = location
    } label: {
      HStack(alignment: .top, spacing: Spacing.space3) {
        Image(systemName: systemImage)
          .shadowFont(.title3)
          .foregroundStyle(ShadowColor.accentText)
          .frame(width: ShadowMetrics.tapTarget)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          message.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Image(systemName: selection == location ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(selection == location ? ShadowColor.accentText : ShadowColor.textTertiary)
          .accessibilityHidden(true)
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .shadowCard()
    .accessibilityAddTraits(selection == location ? .isSelected : [])
    .accessibilityIdentifier(identifier)
  }
}
