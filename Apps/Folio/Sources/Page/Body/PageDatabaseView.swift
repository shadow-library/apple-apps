import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A database's page: its header stays above the rows, which scroll by themselves.
struct PageDatabaseView: View {
  let model: PageModel
  let contents: PageContents
  @State private var height: CGFloat = 0
  @State private var headerHeight: CGFloat = 0

  private var header: PageHeader { contents.header }

  var body: some View {
    VStack(spacing: Spacing.space2) {
      // A long summary, many banners or many links never leave the rows without room.
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          PageHeaderView(model: model, contents: contents, style: .bar)
          if header.standing == .live { BacklinksSection(model: model, title: header.page.title, isBlank: true, isFolded: true) }
        }
        .padding(.horizontal, Spacing.space5)
        .padding(.bottom, Spacing.space1)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { headerHeight = $0 })
      }
      .scrollBounceBehavior(.basedOnSize)
      .scrollDisabled(model.coverPlace != nil)
      .frame(height: min(headerHeight, max(height * 0.45, Self.shortest)))
      DatabaseView(database: model.page, style: .page).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { height = $0 })
    .onAppear {
      if model.title.text.isEmpty, header.isEditable, header.standing == .live { model.titleRequest = .all }
    }
  }

  private static let shortest: CGFloat = 96
}
