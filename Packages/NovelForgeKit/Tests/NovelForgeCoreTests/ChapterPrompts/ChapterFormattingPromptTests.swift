import Testing

@testable import NovelForgeCore

@Suite("Chapter formatting in prompts", TestTimeLimit.quick)
struct ChapterFormattingPromptTests {
  private static let writers = [
    chapterGenerationSystem(ResolvedWordTarget(min: 1, max: 3, aim: 2)), chapterRevisionSystem, chatRefineSystem,
  ]
  private static let editors = [chapterRevisionSystem, chapterExpandSystem, chapterFixSystem, chatRefineSystem]
  private static let reviewers = [chapterJudgeSystem, editorialReviewSystem]

  @Test func shouldTellEveryWriterTheSameFormatting() {
    for prompt in Self.writers { #expect(prompt.contains(chapterFormatting)) }
  }

  @Test func shouldTellEveryEditorToKeepWhatIsSetApart() {
    for prompt in Self.editors { #expect(prompt.contains(keepFormatting)) }
  }

  @Test func shouldTellEveryReviewerTheImagesAreTheAuthors() {
    for prompt in Self.reviewers { #expect(prompt.contains("Image lines (![caption](image:key))")) }
  }
}
