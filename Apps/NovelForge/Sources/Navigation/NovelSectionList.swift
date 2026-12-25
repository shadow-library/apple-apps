import ShadowDesignSystem
import SwiftUI

struct NovelSectionList: View {
  @Bindable var navigator: NovelNavigator
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    List(NovelSection.allCases, selection: $navigator.section) { section in
      ShadowSidebarLabel(Text(section.title), systemImage: section.systemImage)
        .accessibilityIdentifier(NavigationAccessibilityID.sectionRow(section.accessibilityKey))
    }
    .listStyle(.sidebar)
    .tint(ShadowColor.accent)
    .navigationSplitViewColumnWidth(
      min: typeSize.isAccessibilitySize ? 300 : 160, ideal: typeSize.isAccessibilitySize ? 340 : 190, max: typeSize.isAccessibilitySize ? 420 : 260)
  }
}
