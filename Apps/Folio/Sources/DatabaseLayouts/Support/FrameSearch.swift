import CoreGraphics

nonisolated enum FrameSearch {
  /// The item a height falls on, and whether on its lower half. Above the first and below the last the nearest one answers.
  static func item(at y: CGFloat, in frames: [(id: some Hashable, frame: CGRect)]) -> (index: Int, isLowerHalf: Bool)? {
    guard !frames.isEmpty else { return nil }
    var (low, high) = (0, frames.count - 1)
    while low < high {
      let middle = (low + high) / 2
      if frames[middle].frame.maxY > y { high = middle } else { low = middle + 1 }
    }
    return (low, y > frames[low].frame.midY)
  }
}
