import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A page in the sidebar's tree. The Mac has the arrow before the page, as its lists do; under a finger it is after the page, where it can be large enough to hit.
struct OutlineRow: View {
  let line: SidebarTree.Line
  let outline: SidebarOutline
  @State private var isHovered = false
  #if os(macOS)
    @State private var size = CGSize.zero
  #endif
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    HStack(spacing: Spacing.space1) {
      Color.clear.frame(width: Self.indent(line.depth), height: 1)
      if !Self.isTouch { chevron }
      OutlinePageLabel(page: line.page)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(LibraryAccessibilityID.outlinePage(line.id))
        .accessibilityActions { if line.hasChildren { toggle } }
        .choosing(.place(.page(line.id)), in: outline)
      if isHovered { addButton }
      if Self.isTouch { chevron }
    }
    .frame(minHeight: Self.isTouch ? ShadowMetrics.rowTouch : ShadowMetrics.controlMacSm)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .overlay { OutlineDropMark(page: line.id, outline: outline) }
    #if os(macOS)
      .listRowDrag {
        PageDrag.beginContents(line.page)
      } preview: {
        OutlinePageLabel(page: line.page).fixedSize().padding(.horizontal, Spacing.space2).frame(height: ShadowMetrics.rowMac)
      }
      .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
      .onDrop(of: [PageDrag.type], delegate: OutlineDropDelegate(place: place, size: size))
    #endif
    .contextMenu {
      Group {
        PageActionsMenu(page: line.id, known: line.page)
        OutlineStepItems(page: line.id, outline: outline)
      }
      .shadowMenuContent()
    }
    #if os(iOS)
      .itemProvider { PageDrag.begin(line.page) }
      .background { ListRowDrop(type: PageDrag.type, hover: { place.hover($0) }, leave: place.leave, take: { place.take($0) }) }
    #endif
  }

  private var place: OutlineDropPlace { OutlineDropPlace(page: line.id, outline: outline, isMirrored: direction == .rightToLeft) }

  @ViewBuilder
  private var chevron: some View {
    if line.hasChildren {
      toggle
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .accessibilityIdentifier(LibraryAccessibilityID.outlineExpand(line.id))
    } else {
      Color.clear.frame(width: Self.chevronSize.width, height: Self.chevronSize.height)
    }
  }

  private var toggle: some View {
    Button {
      withAnimation(.shadow(.fast)) { outline.setOpen(!line.isOpen, line.id) }
    } label: {
      Label {
        line.isOpen ? Text("Hide Subpages", tableName: "Workspace") : Text("Show Subpages", tableName: "Workspace")
      } icon: {
        Image(systemName: "chevron.forward")
          .shadowFont(.caption)
          .shadowSidebarRowForeground(.textSecondary)
          .rotationEffect(.degrees(line.isOpen ? (direction == .rightToLeft ? -90 : 90) : 0))
          .frame(width: Self.chevronSize.width, height: Self.chevronSize.height)
          .contentShape(Rectangle())
      }
    }
  }

  @ViewBuilder
  private var addButton: some View {
    if let variant = line.page.variant.known {
      Button {
        outline.actions.new(.page, in: variant == .database ? .database(line.id) : .page(line.id))
      } label: {
        Label {
          variant == .database ? Text("New Row", tableName: "Workspace") : Text("New Subpage", tableName: "Workspace")
        } icon: {
          Image(systemName: "plus")
            .shadowSidebarRowForeground(.textSecondary)
            .frame(width: Spacing.space5, height: ShadowMetrics.controlMacSm)
            .contentShape(Rectangle())
        }
        .labelStyle(.iconOnly)
      }
      .buttonStyle(.plain)
      .help(variant == .database ? Text("New Row", tableName: "Workspace") : Text("New Subpage", tableName: "Workspace"))
      .accessibilityIdentifier(LibraryAccessibilityID.outlineAdd(line.id))
    }
  }

  static var isTouch: Bool { ShadowDensity.current == .touch }

  private static var chevronSize: CGSize {
    isTouch ? CGSize(width: ShadowMetrics.tapTarget, height: ShadowMetrics.tapTarget) : CGSize(width: Spacing.space4, height: ShadowMetrics.controlMacSm)
  }

  /// Deep branches stop moving in, so that their titles keep some room.
  static func indent(_ depth: Int) -> CGFloat { CGFloat(min(depth, deepest)) * step }

  static let step: CGFloat = Spacing.space4
  static let deepest = 8
}

/// A view of its own, so that a row's neighbors are looked for only when its menu opens.
private struct OutlineStepItems: View {
  let page: PageID
  let outline: SidebarOutline

  var body: some View {
    Section {
      Button {
        outline.step(page, by: -1)
      } label: {
        Label(title: { Text("Move Up", tableName: "Workspace") }, icon: { Image(systemName: "arrow.up") })
      }
      .disabled(outline.neighbor(of: page, at: -1) == nil)
      .accessibilityIdentifier(LibraryAccessibilityID.menuUp)
      Button {
        outline.step(page, by: 1)
      } label: {
        Label(title: { Text("Move Down", tableName: "Workspace") }, icon: { Image(systemName: "arrow.down") })
      }
      .disabled(outline.neighbor(of: page, at: 1) == nil)
      .accessibilityIdentifier(LibraryAccessibilityID.menuDown)
    }
  }
}

/// A page's icon and title on one line.
struct OutlinePageLabel: View {
  let page: PageSummary

  var body: some View {
    HStack(spacing: Spacing.space2) {
      icon
      PageWords.text(page)
        .shadowSidebarRowForeground(page.title.isEmpty ? .textSecondary : .textPrimary)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
      if page.isLocked {
        Image(systemName: "lock")
          .shadowFont(.caption)
          .shadowSidebarRowForeground(.textTertiary)
          .accessibilityLabel(Text("Locked", tableName: "Workspace"))
      }
    }
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder
  private var icon: some View {
    if let icon = page.icon {
      PageIconView(icon: icon, variant: page.variant.known ?? .page, side: Self.iconSide)
    } else {
      Image(systemName: PageIconView.systemImage(of: page.variant.known ?? .page))
        .shadowSidebarRowForeground(.textSecondary)
        .frame(width: Self.iconSide, height: Self.iconSide)
        .accessibilityHidden(true)
    }
  }

  private static var iconSide: CGFloat { ShadowDensity.current == .touch ? Spacing.space6 : Spacing.space5 }
}

/// Around a row that takes what is dragged over it.
struct OutlineDropFrame: View {
  var body: some View { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(ShadowColor.accent, lineWidth: 2).allowsHitTesting(false) }
}

/// Reads the drop by itself, so that a drag over the tree redraws only the lines it touches.
private struct OutlineDropMark: View {
  let page: PageID
  let outline: SidebarOutline

  var body: some View {
    if let drop = outline.drop, drop.line == page {
      switch drop.mark {
      case .inside: OutlineDropFrame()
      case .above(let depth): line(depth, .top)
      case .below(let depth): line(depth, .bottom)
      }
    }
  }

  private func line(_ depth: Int, _ edge: Alignment) -> some View {
    Capsule()
      .fill(ShadowColor.accent)
      .frame(height: 2)
      .padding(.leading, OutlineRow.indent(depth) + (OutlineRow.isTouch ? 0 : Spacing.space4))
      .frame(maxHeight: .infinity, alignment: edge)
  }
}

/// A row of the tree while pages are dragged over it.
private struct OutlineDropPlace {
  let page: PageID
  let outline: SidebarOutline
  let isMirrored: Bool

  func hover(_ pages: [PageID], at point: CGPoint, in size: CGSize) -> Bool {
    let x = isMirrored ? size.width - point.x : point.x
    outline.drag(pages, over: page, height: size.height > 0 ? point.y / size.height : 0.5, depth: Int(max(x - OutlineRow.step, 0) / OutlineRow.step))
    return outline.drop != nil
  }

  func leave() { outline.dragLeft(page) }

  #if os(iOS)
    func hover(_ drag: ListRowDrop.Drag) -> Bool { hover(PageDrag.pages(named: drag.names), at: drag.point, in: drag.size) }
    func take(_ drag: ListRowDrop.Drag) { if hover(drag) { outline.performDrop(PageDrag.pages(named: drag.names)) } }
  #endif
}

#if os(macOS)
  private struct OutlineDropDelegate: DropDelegate {
    let place: OutlineDropPlace
    let size: CGSize

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [PageDrag.type]) }
    func dropEntered(info: DropInfo) { _ = place.hover(PageDrag.pages, at: info.location, in: size) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: place.hover(PageDrag.pages, at: info.location, in: size) ? .move : .forbidden) }
    func dropExited(info: DropInfo) { place.leave() }

    func performDrop(info: DropInfo) -> Bool {
      _ = place.hover(PageDrag.pages, at: info.location, in: size)
      return place.outline.performDrop(PageDrag.pages)
    }
  }
#endif
