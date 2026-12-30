import ShadowDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// Where a picture stands in its viewer at each scale, centered in the area kept free of bars while it is smaller than that.
nonisolated struct PictureZoom: Equatable, Sendable {
  static let scales: ClosedRange<CGFloat> = 1...6
  static let doubleTapScale: CGFloat = 2.5

  let fitted: CGSize
  let area: CGRect

  init(picture: CGSize, area: CGRect) {
    self.area = area
    guard picture.width > 0, picture.height > 0, area.width > 0, area.height > 0 else {
      fitted = .zero
      return
    }
    let share = min(area.width / picture.width, area.height / picture.height)
    fitted = CGSize(width: picture.width * share, height: picture.height * share)
  }

  func size(at scale: CGFloat) -> CGSize {
    CGSize(width: fitted.width * scale, height: fitted.height * scale)
  }

  func origin(at scale: CGFloat) -> CGPoint {
    let size = size(at: scale)
    return CGPoint(x: area.minX + max(0, (area.width - size.width) / 2), y: area.minY + max(0, (area.height - size.height) / 2))
  }

  /// The offset that puts `place`, a point of the fitted picture, under `point` in the viewer, never past the picture's edge.
  func offset(placing place: CGPoint, under point: CGPoint, at scale: CGFloat) -> CGPoint {
    let (size, origin) = (size(at: scale), origin(at: scale))
    return CGPoint(
      x: min(max(place.x * scale - point.x, -origin.x), max(-origin.x, size.width - area.maxX)),
      y: min(max(place.y * scale - point.y, -origin.y), max(-origin.y, size.height - area.maxY)))
  }
}

struct ZoomedImageView: View {
  let zoomed: ZoomedImage
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZoomingPicture(zoomed: zoomed, reduceMotion: reduceMotion)
      .ignoresSafeArea()
      .modifier(PictureSaving(file: zoomed.file))
      .shadowSheetHeader(
        Text(verbatim: zoomed.label), contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Close", tableName: "Reader"), identifier: ReaderAccessibilityID.zoomClose) { dismiss() }
      )
      #if os(macOS)
        .frame(minWidth: 520, minHeight: 480)
      #endif
  }
}

/// A Mac saves the picture where its owner says. An iPhone or iPad hands it to the share sheet, which saves it to Photos or Files.
private struct PictureSaving: ViewModifier {
  let file: PictureFile
  #if os(macOS)
    @State private var isSaving = false
    @State private var hasFailed = false
  #else
    @State private var shared: URL?
  #endif

  func body(content: Content) -> some View {
    #if os(macOS)
      content
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button {
              isSaving = true
            } label: {
              Text("Save Picture…", tableName: "Reader")
            }
            .keyboardShortcut("s")
            .accessibilityIdentifier(ReaderAccessibilityID.zoomSave)
          }
        }
        .fileExporter(isPresented: $isSaving, document: file, contentType: file.type, defaultFilename: file.name) { result in
          if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled { hasFailed = true }
        }
        .shadowAlert(Text("The picture couldn’t be saved", tableName: "Reader"), isPresented: $hasFailed) {
          Button {
          } label: {
            Text("OK", tableName: "Reader")
          }
        }
    #else
      content
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            if let shared {
              ShareLink(item: shared) { Label(title: { Text("Save or Share", tableName: "Reader") }, icon: { Image(systemName: "square.and.arrow.up") }) }
                .accessibilityIdentifier(ReaderAccessibilityID.zoomSave)
            }
          }
        }
        .task { shared = try? await file.writeForSharing() }
        .onDisappear { if let shared { try? FileManager.default.removeItem(at: shared.deletingLastPathComponent()) } }
    #endif
  }
}

private struct ZoomingPicture {
  let zoomed: ZoomedImage
  let reduceMotion: Bool
}

#if canImport(UIKit)
  extension ZoomingPicture: UIViewRepresentable {
    func makeUIView(context: Context) -> PictureScrollView { PictureScrollView(zoomed) }

    func updateUIView(_ view: PictureScrollView, context: Context) { view.reduceMotion = reduceMotion }
  }

  private final class PictureScrollView: UIScrollView, UIScrollViewDelegate {
    var reduceMotion = false
    private let picture: UIImageView
    private var zoom: PictureZoom?

    init(_ zoomed: ZoomedImage) {
      picture = UIImageView(image: zoomed.image)
      super.init(frame: .zero)
      picture.isAccessibilityElement = true
      picture.accessibilityLabel = zoomed.label
      picture.accessibilityIdentifier = ReaderAccessibilityID.zoomImage
      addSubview(picture)
      delegate = self
      contentInsetAdjustmentBehavior = .never
      minimumZoomScale = PictureZoom.scales.lowerBound
      maximumZoomScale = PictureZoom.scales.upperBound
      let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
      doubleTap.numberOfTapsRequired = 2
      addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
      super.layoutSubviews()
      let zoom = PictureZoom(picture: picture.image?.size ?? .zero, area: CGRect(origin: .zero, size: bounds.size).inset(by: safeAreaInsets))
      guard zoom != self.zoom else { return }
      self.zoom = zoom
      zoomScale = PictureZoom.scales.lowerBound
      picture.frame = CGRect(origin: .zero, size: zoom.fitted)
      contentSize = zoom.fitted
      center(zoom)
      contentOffset = zoom.offset(placing: .zero, under: .zero, at: zoomScale)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
      if let zoom { center(zoom) }
    }

    private func center(_ zoom: PictureZoom) {
      let origin = zoom.origin(at: zoomScale)
      contentInset = UIEdgeInsets(top: origin.y, left: origin.x, bottom: bounds.height - zoom.area.maxY, right: bounds.width - zoom.area.maxX)
    }

    @objc private func doubleTapped(_ tap: UITapGestureRecognizer) {
      guard let zoom else { return }
      let place = tap.location(in: picture)
      let point = CGPoint(x: tap.location(in: self).x - contentOffset.x, y: tap.location(in: self).y - contentOffset.y)
      let scale = zoomScale > PictureZoom.scales.lowerBound ? PictureZoom.scales.lowerBound : PictureZoom.doubleTapScale
      UIView.animate(withDuration: reduceMotion ? 0 : 0.3) {
        self.zoomScale = scale
        self.contentOffset = zoom.offset(placing: place, under: point, at: scale)
      }
    }
  }
#else
  extension ZoomingPicture: NSViewRepresentable {
    func makeNSView(context: Context) -> PictureScrollView { PictureScrollView(zoomed) }

    func updateNSView(_ view: PictureScrollView, context: Context) { view.reduceMotion = reduceMotion }
  }

  private final class PictureScrollView: NSScrollView {
    var reduceMotion = false
    private let picture = NSImageView()
    private var zoom: PictureZoom?

    init(_ zoomed: ZoomedImage) {
      super.init(frame: .zero)
      picture.image = zoomed.image
      picture.imageScaling = .scaleProportionallyUpOrDown
      picture.setAccessibilityLabel(zoomed.label)
      picture.setAccessibilityIdentifier(ReaderAccessibilityID.zoomImage)
      contentView = CenteringClipView()
      documentView = picture
      drawsBackground = false
      hasHorizontalScroller = true
      hasVerticalScroller = true
      autohidesScrollers = true
      allowsMagnification = true
      minMagnification = PictureZoom.scales.lowerBound
      maxMagnification = PictureZoom.scales.upperBound
      let doubleClick = NSClickGestureRecognizer(target: self, action: #selector(doubleClicked(_:)))
      doubleClick.numberOfClicksRequired = 2
      addGestureRecognizer(doubleClick)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
      super.layout()
      let area = CGRect(x: 0, y: 0, width: bounds.width - contentInsets.left - contentInsets.right, height: bounds.height - contentInsets.top - contentInsets.bottom)
      let zoom = PictureZoom(picture: picture.image?.size ?? .zero, area: area)
      guard zoom != self.zoom else { return }
      self.zoom = zoom
      magnification = PictureZoom.scales.lowerBound
      picture.setFrameSize(zoom.fitted)
    }

    @objc private func doubleClicked(_ click: NSClickGestureRecognizer) {
      let scale = magnification > PictureZoom.scales.lowerBound ? PictureZoom.scales.lowerBound : PictureZoom.doubleTapScale
      let place = contentView.convert(click.location(in: picture), from: picture)
      (reduceMotion ? self : animator()).setMagnification(scale, centeredAt: place)
    }
  }

  private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
      var bounds = super.constrainBoundsRect(proposed)
      guard let document = documentView?.frame else { return bounds }
      if bounds.width > document.width { bounds.origin.x = document.midX - bounds.width / 2 }
      if bounds.height > document.height { bounds.origin.y = document.midY - bounds.height / 2 }
      return bounds
    }
  }
#endif

extension View {
  func zoomsImage(_ zoomed: Binding<ZoomedImage?>) -> some View {
    #if os(iOS)
      fullScreenCover(item: zoomed) { ZoomedImageView(zoomed: $0) }
    #else
      sheet(item: zoomed) { ZoomedImageView(zoomed: $0) }
    #endif
  }
}
