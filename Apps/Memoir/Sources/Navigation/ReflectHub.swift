import Foundation
import ShadowDesignSystem
import SwiftUI

struct ReflectHub: View {
  let map: MemoirNavigationMap

  var body: some View {
    List {
      ForEach(map.hubSections) { section in
        Section {
          ForEach(map.listed(in: section)) { destination in
            NavigationLink(value: MemoirRoute.destination(destination)) {
              ShadowListRow(title: Text(destination.title)) { ShadowSymbolTile(systemImage: destination.systemImage) }
            }
            .accessibilityIdentifier(NavigationAccessibilityID.reflectHubRow(destination.rawValue))
          }
        } header: {
          Text(section.title)
        }
      }
    }
    .navigationTitle(Text(MemoirTab.reflect.title))
    .shadowScreen(.root)
  }
}
