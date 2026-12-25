#if os(iOS)
  import ShadowTestSupport
  import SwiftUI
  import Testing
  import UIKit

  @testable import Folio

  @Suite("Drops on the rows of a list", TestTimeLimit.standard)
  @MainActor
  struct ListRowDropTests {
    private struct Rows: View {
      var body: some View {
        List {
          Section {
            Text(verbatim: "Row").background { ListRowDropTests.drop }
          } header: {
            Text(verbatim: "Header").background { ListRowDropTests.drop }
          }
        }
      }
    }

    private static let drop = ListRowDrop(type: PageDrag.type, hover: { _ in true }, leave: {}, take: { _ in })

    /// Without it nothing can be dropped on a row, and nothing else would say so: it rests on how the system builds a list.
    @Test("should take drops for the cells of a row and of a header")
    func shouldReachTheCells() async throws {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
      window.windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
      window.rootViewController = UIHostingController(rootView: Rows())
      window.isHidden = false
      defer { window.isHidden = true }
      window.layoutIfNeeded()
      try await LibraryBench.until { Self.targets(in: window).count == 2 }
      #expect(Self.targets(in: window).allSatisfy { $0 is UICollectionReusableView })
    }

    @Test("should give a cell one interaction, whatever rows it shows")
    func shouldAddOne() {
      let (window, cell) = (UIWindow(), UICollectionReusableView())
      window.addSubview(cell)
      for _ in 0..<2 {
        let view = ListRowDropView(Self.drop)
        cell.addSubview(view)
        view.reachCell()
        view.removeFromSuperview()
      }
      #expect(cell.interactions.filter { $0 is UIDropInteraction }.count == 1)
    }

    private static func targets(in view: UIView) -> [UIView] {
      let own = view.interactions.contains { ($0 as? UIDropInteraction)?.delegate === ListRowDrops.shared }
      return (own ? [view] : []) + view.subviews.flatMap(targets)
    }
  }
#endif
