#if os(iOS)
  import ShadowDesignSystem
  import SwiftUI
  import UIKit
  import UniformTypeIdentifiers

  /// Takes what is dropped on a row or a header of a `List`, whose cell it lies in. On iOS a list claims the drags of its own rows and refuses them, so that no `onDrop`,
  /// `dropDestination` or `onInsert` in it hears of them. The system asks from the inside out, though, and the cell comes before the list.
  struct ListRowDrop: UIViewRepresentable {
    /// Something of the app's own over the row, by the names its drag was given.
    struct Drag {
      let names: [String]
      /// In the row, whose size may be smaller than that of its cell.
      let point: CGPoint
      let size: CGSize
    }

    let type: UTType
    /// Shows where it would go; false where it cannot.
    let hover: (Drag) -> Bool
    let leave: () -> Void
    let take: (Drag) -> Void

    func makeUIView(context: Context) -> ListRowDropView { ListRowDropView(self) }

    func updateUIView(_ view: ListRowDropView, context: Context) {
      view.row = self
      view.reachCell()
    }
  }

  /// Marks the row its cell shows. It takes no touches, so the row's taps, swipes and menus stay as they are.
  final class ListRowDropView: UIView {
    var row: ListRowDrop

    init(_ row: ListRowDrop) {
      self.row = row
      super.init(frame: .zero)
      isUserInteractionEnabled = false
      accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      reachCell()
    }

    /// Only in a window is the view inside its cell. The cell keeps the interaction for the rows it shows later, also in the middle of a drag.
    func reachCell() {
      let cell = sequence(first: self as UIView, next: \.superview).first { $0 is UICollectionReusableView }
      guard window != nil, let cell, !cell.interactions.contains(where: { ($0 as? UIDropInteraction)?.delegate === ListRowDrops.shared }) else { return }
      cell.addInteraction(UIDropInteraction(delegate: ListRowDrops.shared))
    }

    fileprivate static func find(in view: UIView) -> ListRowDropView? {
      for part in view.subviews { if let found = part as? ListRowDropView ?? find(in: part) { return found } }
      return nil
    }
  }

  /// Hands what is held over a cell to the row it shows by then.
  final class ListRowDrops: NSObject, UIDropInteractionDelegate {
    static let shared = ListRowDrops()

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
      guard let view = view(interaction) else { return false }
      return session.hasItemsConforming(toTypeIdentifiers: [view.row.type.identifier])
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
      guard let view = view(interaction), view.row.hover(drag(session, over: view)) else { return UIDropProposal(operation: .forbidden) }
      // A move that the drag does not allow would count as no drop at all.
      return UIDropProposal(operation: session.allowsMoveOperation ? .move : .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) { view(interaction)?.row.leave() }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) { view(interaction)?.row.leave() }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
      if let view = view(interaction) { view.row.take(drag(session, over: view)) }
    }

    private func view(_ interaction: UIDropInteraction) -> ListRowDropView? { interaction.view.flatMap(ListRowDropView.find) }

    private func drag(_ session: any UIDropSession, over view: ListRowDropView) -> ListRowDrop.Drag {
      let items = session.localDragSession?.items ?? session.items
      return ListRowDrop.Drag(names: DragName.names(in: items.map(\.itemProvider)), point: session.location(in: view), size: view.bounds.size)
    }
  }

  /// Takes what is dropped between a row and its neighbors, and shows where it would go.
  struct ListRowInsertion: ViewModifier {
    let type: UTType
    let accepts: ([String]) -> Bool
    let take: ([String], VerticalEdge) -> Void
    @State private var edge: VerticalEdge?

    func body(content: Content) -> some View {
      content
        .overlay(alignment: edge == .bottom ? .bottom : .top) {
          if edge != nil { Capsule().fill(ShadowColor.accent).frame(height: 2).allowsHitTesting(false).accessibilityHidden(true) }
        }
        .background {
          ListRowDrop(
            type: type,
            hover: { drag in
              edge = accepts(drag.names) ? Self.edge(of: drag) : nil
              return edge != nil
            }, leave: { edge = nil }, take: { drag in if accepts(drag.names) { take(drag.names, Self.edge(of: drag)) } })
        }
    }

    private static func edge(of drag: ListRowDrop.Drag) -> VerticalEdge { drag.point.y < drag.size.height / 2 ? .top : .bottom }
  }
#endif
