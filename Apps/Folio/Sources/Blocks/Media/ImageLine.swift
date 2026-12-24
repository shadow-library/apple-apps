import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A picture with its caption. Its height is known before it is loaded, and a handle at its edge sets its width.
struct ImageLine: View {
  let context: BlockContext
  let block: BlockModel
  @Binding var hasCaret: Bool
  @State private var available: CGFloat = 0
  @State private var pulled: CGFloat?
  @State private var isHovered = false

  private var id: BlockID { block.id }
  private var attributes: BlockAttributes { block.block.attributes }

  var body: some View {
    VStack(alignment: attributes.alignment.horizontal, spacing: Spacing.space1) {
      if let file = attributes.file {
        picture(file)
        if showsCaption {
          BlockWords(context: context, block: block, place: .caption(id), style: context.style(of: block.block, at: .caption(id)), label: Text("Caption", tableName: "Blocks")) {
            hasCaret = $0
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } else {
        MissingFile(title: Text("Add an image", tableName: "Blocks"), systemImage: "photo", id: id, isEditable: context.isEditable) {
          context.surface.chooseFiles(.images, at: .replacing(id))
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: Alignment(horizontal: attributes.alignment.horizontal, vertical: .top))
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { available = $0 }
  }

  private var showsCaption: Bool { !attributes.caption.isEmpty || (context.isEditable && (hasCaret || block.isSelected || block.caret?.place == .caption(id))) }

  private func picture(_ file: FileReference) -> some View {
    let size = ImageMeasure.size(of: file, permille: attributes.widthPermille, in: available)
    let width = pulled ?? size.width
    let height = size.width > 0 ? size.height * width / size.width : 0
    return AttachmentImage(file: file, side: max(width, height))
      .frame(width: width, height: height)
      .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .modifier(ObjectSelection(context: context, id: id))
      .background { spoken }
      .overlay { if block.isSelected { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(ShadowColor.accent, lineWidth: 2) } }
      .overlay(alignment: attributes.alignment == .trailing ? .leading : .trailing) { if context.isEditable, isHovered || block.isSelected || pulled != nil { handle(size.width) } }
      .onHover { isHovered = $0 }
      .accessibilityElement(children: .contain)
  }

  /// The picture itself says nothing, so this stands for it.
  private var spoken: some View {
    Color.clear
      .accessibilityElement()
      .accessibilityLabel(Text(verbatim: attributes.caption.isEmpty ? BlockNames.title(of: .image) : attributes.caption.plain))
      .accessibilityAddTraits([.isImage, .isButton])
      .accessibilityAction { context.surface.open(id, in: context.model, view: context.view) }
      .accessibilityIdentifier(BlocksAccessibilityID.part(.open, id))
  }

  private func handle(_ width: CGFloat) -> some View {
    let sides: CGFloat = attributes.alignment == .center ? 2 : 1
    let direction: CGFloat = attributes.alignment == .trailing ? -1 : 1
    return ResizeHandle(identifier: BlocksAccessibilityID.part(.resize, id), label: Text("Width", tableName: "Blocks"), value: Text(verbatim: percent(width))) { delta in
      pulled = min(max(width + delta * direction * sides, ImageMeasure.narrowest), max(available, ImageMeasure.narrowest))
    } ended: { delta in
      pulled = nil
      set(ImageMeasure.permille(afterDragging: width, by: delta * direction, sides: sides, in: available))
    } stepped: { step in
      set(ImageMeasure.permille(afterDragging: width, by: available * 0.05 * CGFloat(step), in: available))
    }
    .padding(.horizontal, Spacing.space1)
  }

  private func percent(_ width: CGFloat) -> String { available > 0 ? (Double(width / available)).formatted(.percent.precision(.fractionLength(0))) : "" }

  private func set(_ permille: Int) { context.model.perform { $0.updateAttributes(of: [id]) { $0.widthPermille = permille } } }
}

extension BlockAlignment {
  var horizontal: HorizontalAlignment {
    switch self {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }
}

/// A small upright bar that is pulled sideways. With the keyboard and VoiceOver it moves in steps.
struct ResizeHandle: View {
  let identifier: String
  let label: Text
  let value: Text
  /// Distances grow towards the trailing edge.
  let changed: (CGFloat) -> Void
  let ended: (CGFloat) -> Void
  let stepped: (Int) -> Void
  var height: CGFloat = 40
  @Environment(\.layoutDirection) private var direction
  @State private var isHovered = false
  @GestureState private var isPulled = false

  init(
    identifier: String, label: Text, value: Text, height: CGFloat = 40, changed: @escaping (CGFloat) -> Void, ended: @escaping (CGFloat) -> Void, stepped: @escaping (Int) -> Void
  ) {
    self.identifier = identifier
    self.label = label
    self.value = value
    self.height = height
    self.changed = changed
    self.ended = ended
    self.stepped = stepped
  }

  var body: some View {
    Capsule().fill(isHovered || isPulled ? ShadowColor.accent : ShadowColor.borderControl)
      .overlay { Capsule().strokeBorder(ShadowColor.surfaceCard) }
      .frame(width: 6, height: height)
      .frame(width: ShadowDensity.current == .touch ? 28 : 14)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .resizePointer()
      // The handle moves with what it resizes, so its own coordinates would run away under the pointer.
      .highPriorityGesture(
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
          .updating($isPulled) { _, state, _ in state = true }
          .onChanged { changed(distance($0)) }
          .onEnded { ended(distance($0)) }
      )
      .accessibilityElement()
      .accessibilityLabel(label)
      .accessibilityValue(value)
      .accessibilityAdjustableAction { step in
        switch step {
        case .increment: stepped(1)
        case .decrement: stepped(-1)
        @unknown default: break
        }
      }
      .accessibilityIdentifier(identifier)
  }

  private func distance(_ drag: DragGesture.Value) -> CGFloat { direction == .rightToLeft ? -drag.translation.width : drag.translation.width }
}

/// A picture or a file block that holds none yet.
struct MissingFile: View {
  let title: Text
  let systemImage: String
  let id: BlockID
  let isEditable: Bool
  let choose: () -> Void

  var body: some View {
    Button(action: choose) {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
      .shadowFont(.callout)
      .foregroundStyle(ShadowColor.textSecondary)
      .modifier(BlockCard())
    }
    .buttonStyle(.plain)
    .disabled(!isEditable)
    .accessibilityIdentifier(BlocksAccessibilityID.part(.choose, id))
  }
}
