import SwiftUI
import UniformTypeIdentifiers

extension EnvironmentValues {
  @Entry var shadowPreviewDropTarget: Bool?
}

extension View {
  @_spi(Preview) public func shadowPreviewDropTarget(_ isTargeted: Bool?) -> some View {
    environment(\.shadowPreviewDropTarget, isTargeted)
  }
}

public struct ShadowFileDropZone<Content: View>: View {
  private let drop: ShadowFileDrop
  private let content: (Bool) -> Content

  @State private var isDropTargeted = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.shadowPreviewDropTarget) private var previewTarget
  @Environment(\.colorSchemeContrast) private var contrast

  public init(onDrop: @escaping ([URL]) -> Bool, @ViewBuilder content: @escaping (_ isTargeted: Bool) -> Content) {
    drop = .addresses(onDrop)
    self.content = content
  }

  /// For files that another app hands over by what is in them, as on iPhone and iPad. A provider loads only what is asked of it before `onDrop` returns.
  public init(of types: [UTType], onDrop: @escaping ([NSItemProvider]) -> Bool, @ViewBuilder content: @escaping (_ isTargeted: Bool) -> Content) {
    drop = .contents(types, onDrop)
    self.content = content
  }

  private var isTargeted: Bool { previewTarget ?? isDropTargeted }
  private var cornerRadius: CGFloat { ShadowDensity.current == .touch ? Radius.xxl : Radius.lg }

  public var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    content(isTargeted)
      .padding(Spacing.space6)
      .frame(maxWidth: .infinity)
      .background(isTargeted ? ShadowColor.accentSoft : Color.clear, in: shape)
      .overlay {
        shape.strokeBorder(
          isTargeted ? ShadowColor.accent : (contrast == .increased ? ShadowColor.borderStrong : ShadowColor.borderInteractive),
          style: StrokeStyle(lineWidth: isTargeted ? 1.5 : 1, dash: [6, 4])
        )
      }
      .contentShape(shape)
      .modifier(ShadowFileDropModifier(drop: drop, isTargeted: $isDropTargeted))
      .opacity(isEnabled ? 1 : ShadowOpacity.disabled)
      .shadowAnimation(.fast, value: isTargeted)
  }
}

private enum ShadowFileDrop {
  case addresses(([URL]) -> Bool)
  case contents([UTType], ([NSItemProvider]) -> Bool)
}

private struct ShadowFileDropModifier: ViewModifier {
  let drop: ShadowFileDrop
  @Binding var isTargeted: Bool

  func body(content: Content) -> some View {
    switch drop {
    case .addresses(let perform):
      content.dropDestination(for: URL.self) { urls, _ in
        perform(urls)
      } isTargeted: {
        isTargeted = $0
      }
    case .contents(let types, let perform): content.onDrop(of: types, isTargeted: $isTargeted, perform: perform)
    }
  }
}
