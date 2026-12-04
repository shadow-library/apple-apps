#if os(iOS)
  import SwiftUI
  import Testing
  import UIKit

  @testable import Catalog

  @MainActor
  @Suite("Catalog render", .serialized, TestTimeLimit.standard)
  struct CatalogRenderTests {
    private static let size = CGSize(width: 402, height: 874)

    private static func distinctColours(_ view: some View) async throws -> Int {
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      let window = UIWindow(windowScene: scene)
      window.frame = CGRect(origin: .zero, size: size)
      window.rootViewController = UIHostingController(rootView: view)
      window.isHidden = false
      defer { window.isHidden = true }
      window.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(250))
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
      let data = try #require(image.cgImage?.dataProvider?.data) as Data
      var colours: Set<UInt32> = []
      data.withUnsafeBytes { buffer in
        for pixel in buffer.bindMemory(to: UInt32.self) {
          colours.insert(pixel)
          if colours.count > 8 { break }
        }
      }
      return colours.count
    }

    @Test("should draw every page of the sidebar")
    func shouldDrawEveryPage() async throws {
      for page in CatalogPage.all {
        let colours: Int
        switch page {
        case .tokens: colours = try await Self.distinctColours(NavigationStack { TokensPage() })
        case .component(let component) where component.layout == .fullBleed:
          colours = try await Self.distinctColours(CatalogDemoHost(component: component) {})
        case .component(let component): colours = try await Self.distinctColours(NavigationStack { component.page })
        }
        #expect(colours > 8, "\(page.id) drew \(colours) colours")
      }
    }

    @Test("should tell a blank page from a drawn one")
    func shouldTellABlankPageFromADrawnOne() async throws {
      #expect(try await Self.distinctColours(Color.white.ignoresSafeArea()) <= 8)
    }
  }
#endif
