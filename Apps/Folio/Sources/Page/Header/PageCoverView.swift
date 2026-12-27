import FolioCore
import PhotosUI
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// The band above the title: a color, or the part of a picture the owner chose.
struct PageCoverView: View {
  let model: PageModel
  let cover: PageCover
  let isEditable: Bool
  @State private var isHovering = false
  @State private var start: Int?
  @FocusState private var isMoverFocused: Bool
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.xxl, style: .continuous)
    ZStack {
      switch cover {
      case .color(let color): FolioPalette.cover(color).ground.color
      case .image(let file, let place): GeometryReader { if $0.size.width > 0 { picture(file, place, in: $0.size) } }
      }
    }
    .frame(height: sizeClass == .compact ? Self.compactHeight : Self.height)
    .frame(maxWidth: .infinity)
    .clipShape(shape)
    .overlay { shape.strokeBorder(ShadowColor.borderSubtle) }
    .overlay(alignment: .bottomTrailing) { if isEditable { controls } }
    .onHover { isHovering = $0 }
    .onChange(of: isEditable) { _, isEditable in if !isEditable { model.coverPlace = nil } }
    .onChange(of: cover) { model.coverPlace = nil }
  }

  private func picture(_ file: FileReference, _ place: Int, in band: CGSize) -> some View {
    let placement = CoverPlacement(width: file.width, height: file.height, in: band)
    let top = placement.top(at: model.coverPlace ?? place)
    return AttachmentImage(file: file, side: max(placement.size.width, placement.size.height), fill: true)
      .frame(width: placement.size.width, height: placement.size.height)
      .position(x: band.width / 2, y: top + placement.size.height / 2)
      .contentShape(Rectangle())
      .gesture(drag(placement), isEnabled: model.coverPlace != nil)
      .overlay { if model.coverPlace != nil { mover } }
  }

  private func drag(_ placement: CoverPlacement) -> some Gesture {
    DragGesture(minimumDistance: 1)
      .onChanged { value in
        let from = start ?? model.coverPlace ?? CoverPlacement.middle
        start = from
        model.coverPlace = placement.place(from, draggedBy: value.translation.height)
      }
      .onEnded { _ in start = nil }
  }

  /// Takes the arrow keys and VoiceOver's swipes while the picture is moved.
  private var mover: some View {
    ShadowColor.accent.opacity(0)
      .contentShape(Rectangle())
      .allowsHitTesting(false)
      .focusable()
      .focused($isMoverFocused)
      .focusEffectDisabled()
      .onKeyPress(keys: [.upArrow, .downArrow]) { press in
        move(by: press.key == .upArrow ? -CoverPlacement.step : CoverPlacement.step)
        return .handled
      }
      .onKeyPress(.return) {
        finishMoving()
        return .handled
      }
      .onKeyPress(.escape) {
        model.coverPlace = nil
        return .handled
      }
      .accessibilityElement()
      .accessibilityLabel(Text("Cover position", tableName: "Page"))
      .accessibilityValue(Text(verbatim: ((model.coverPlace ?? 0) / 10).formatted(.percent)))
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: move(by: CoverPlacement.step)
        case .decrement: move(by: -CoverPlacement.step)
        @unknown default: break
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.coverMover)
      .onAppear { isMoverFocused = true }
  }

  @ViewBuilder
  private var controls: some View {
    if model.coverPlace != nil {
      HStack(spacing: Spacing.space2) {
        Button {
          model.coverPlace = nil
        } label: {
          Text("Cancel", tableName: "Page")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(PageAccessibilityID.coverMoveCancel)
        Button(action: finishMoving) { Text("Done", tableName: "Page") }
          .buttonStyle(.shadowFilled)
          .accessibilityIdentifier(PageAccessibilityID.coverMoveDone)
      }
      .controlSize(.small)
      .background(ShadowColor.surfaceRaised, in: Self.controlShape)
      .padding(Spacing.space3)
    } else {
      Menu {
        CoverMenuItems(model: model, cover: cover, isNewer: false).shadowMenuContent()
      } label: {
        Label {
          Text("Change Cover", tableName: "Page")
        } icon: {
          Image(systemName: "photo.badge.plus")
        }
        .labelStyle(.iconOnly)
      }
      .menuStyle(.button)
      .menuIndicator(.hidden)
      .buttonStyle(.shadowBordered)
      .controlSize(.small)
      .fixedSize()
      .background(ShadowColor.surfaceRaised, in: Self.controlShape)
      .padding(Spacing.space3)
      .opacity(ShadowDensity.current == .touch || isHovering ? 1 : 0)
      .accessibilityIdentifier(PageAccessibilityID.coverMenu)
    }
  }

  private func move(by step: Int) { model.coverPlace = model.coverPlace.map { CoverPlacement.fitted($0 + step) } }

  private func finishMoving() {
    guard case .image(_, let old) = cover, let place = model.coverPlace else { return }
    // The picture stays where it was moved to until the page says so too.
    if place == old { model.coverPlace = nil } else { model.placeCover(at: place) }
  }

  private static let controlShape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
  private static let height: CGFloat = 200
  private static let compactHeight: CGFloat = 132
}

/// What can be done with a page's cover, on the cover itself and in the page's options.
struct CoverMenuItems: View {
  let model: PageModel
  let cover: PageCover?
  /// Whether there is one that only a newer version can read, where `cover` is nil.
  let isNewer: Bool

  var body: some View {
    if isNewer { NewerMenuChoice() }
    Section {
      Button {
        model.isChoosingCoverPhoto = true
      } label: {
        Label {
          Text("Choose from Photos…", tableName: "Page")
        } icon: {
          Image(systemName: "photo.on.rectangle")
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.coverPhotos)
      Button {
        model.isChoosingCoverFile = true
      } label: {
        Label {
          Text("Choose Picture File…", tableName: "Page")
        } icon: {
          Image(systemName: "folder")
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.coverFile)
      Menu {
        ForEach(FolioColor.allCases, id: \.self) { color in
          ShadowMenuChoice(isSelected: cover == .color(color), identifier: PageAccessibilityID.coverColor(color.rawValue)) {
            model.setCover(.color(color))
          } title: {
            Text(FolioPalette.name(color))
          }
        }
        .shadowMenuContent()
      } label: {
        Label {
          Text("Color", tableName: "Page")
        } icon: {
          Image(systemName: "paintpalette")
        }
      }
      .accessibilityIdentifier(PageAccessibilityID.coverColors)
    }
    if case .image(_, let place) = cover {
      Section {
        Menu {
          Group {
            choice(place, CoverPlacement.first, Text("Top", tableName: "Page"), PageAccessibilityID.coverTop)
            choice(place, CoverPlacement.middle, Text("Middle", tableName: "Page"), PageAccessibilityID.coverMiddle)
            choice(place, CoverPlacement.last, Text("Bottom", tableName: "Page"), PageAccessibilityID.coverBottom)
            Divider()
            Button {
              model.coverPlace = place
            } label: {
              Text("Move Picture…", tableName: "Page")
            }
            .accessibilityIdentifier(PageAccessibilityID.coverMove)
          }
          .shadowMenuContent()
        } label: {
          Label {
            Text("Position", tableName: "Page")
          } icon: {
            Image(systemName: "arrow.up.and.down")
          }
        }
        .accessibilityIdentifier(PageAccessibilityID.coverPosition)
      }
    }
    if cover != nil || isNewer {
      Section {
        Button(role: .destructive) {
          model.setCover(nil)
        } label: {
          Label {
            Text("Remove Cover", tableName: "Page")
          } icon: {
            Image(systemName: "trash")
          }
        }
        .accessibilityIdentifier(PageAccessibilityID.coverRemove)
      }
    }
  }

  private func choice(_ place: Int, _ target: Int, _ title: Text, _ identifier: String) -> some View {
    ShadowMenuChoice(isSelected: place == target, identifier: identifier) {
      model.placeCover(at: target)
    } title: {
      title
    }
  }
}

/// The system's pickers for a cover, once on the page's screen, since a menu that asks for one is gone when it opens.
struct CoverPickers: ViewModifier {
  @Bindable var model: PageModel
  @State private var photo: PhotosPickerItem?

  func body(content: Content) -> some View {
    content
      .photosPicker(isPresented: $model.isChoosingCoverPhoto, selection: $photo, matching: .images)
      .fileImporter(isPresented: $model.isChoosingCoverFile, allowedContentTypes: [.image]) { result in
        if case .success(let url) = result { model.setCover(from: .file(url)) }
      }
      .onChange(of: photo) { _, chosen in
        guard let chosen else { return }
        photo = nil
        model.setCover(from: .photo(chosen))
      }
  }
}
