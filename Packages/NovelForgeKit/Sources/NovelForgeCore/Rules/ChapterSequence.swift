public enum ChapterSequence {
  public static func nextWritable(draftChapters: [Int], finalizedChapters: [Int]) -> Int {
    nextWritableChapter(draftChapters: draftChapters, finalizedChapters: finalizedChapters)
  }
}
