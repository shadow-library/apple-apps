import Foundation

nonisolated enum NavigationAccessibilityID {
  static let compactChapters = "novelforge.navigation.compact.chapters"
  static let compactWaiting = "novelforge.navigation.compact.waiting"
  static let compactMore = "novelforge.navigation.compact.more"
  static let compactMoreStory = "novelforge.navigation.compact.more-story"
  static let compactMoreStoryBible = "novelforge.navigation.compact.more-story-bible"
  static let compactMoreNotebook = "novelforge.navigation.compact.more-notebook"
  static let compactMoreOverview = "novelforge.navigation.compact.more-overview"

  static let fixed: [String] = [
    compactChapters,
    compactWaiting,
    compactMore,
    compactMoreStory,
    compactMoreStoryBible,
    compactMoreNotebook,
    compactMoreOverview,
  ]
}
