import Foundation

public enum VideoSeekCalculator {
  static let skew: TimeInterval = 1

  /// Without a step instant, the manifest's offset counts from the flow's start, which can trail the recording's.
  public static func seek(stepStart: Date?, stepOffset: Double?, flowStart: Date?, videos: [Date?]) -> VideoSeek? {
    guard !videos.isEmpty else { return nil }
    if let stepStart {
      let begun = videos.enumerated().compactMap { index, start -> (Int, Date)? in
        guard let start, start <= stepStart.addingTimeInterval(skew) else { return nil }
        return (index, start)
      }
      if let (index, start) = begun.last { return VideoSeek(video: index, seconds: max(0, stepStart.timeIntervalSince(start))) }
    }
    guard let stepOffset else { return nil }
    let lead = flowStart.flatMap { flowStart in videos[0].map { flowStart.timeIntervalSince($0) } } ?? 0
    return VideoSeek(video: 0, seconds: max(0, stepOffset + lead))
  }
}
