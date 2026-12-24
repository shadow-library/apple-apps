/// Which styles open and close between the pieces of a text, for languages whose styles stand inside one another: what opens last closes first, and what lasts
/// longest stands outside.
struct InlineNesting<Wrap: Hashable> {
  struct Step {
    var closes = [Int]()
    var opens = [Int]()
  }

  /// Every pair of an opening and a closing. A style that has to close for another to end opens again as a new pair.
  private(set) var wraps = [Wrap]()
  /// What happens before each piece, and last what closes after all of them.
  private(set) var steps = [Step]()

  init(_ pieces: [[Wrap]]) {
    var ends = [[Wrap: Int]](repeating: [:], count: pieces.count + 1)
    for index in pieces.indices.reversed() { for wrap in pieces[index] { ends[index][wrap] = ends[index + 1][wrap] ?? index + 1 } }
    var open = [Int]()
    for (index, piece) in pieces.enumerated() {
      var step = Step()
      let kept = open.firstIndex { ends[index][wraps[$0]] == nil } ?? open.count
      step.closes = open[kept...].reversed()
      open.removeSubrange(kept...)
      let isOpen = Set(open.map { wraps[$0] })
      let missing = piece.enumerated().filter { !isOpen.contains($0.element) }.sorted { first, second in
        let lengths = (ends[index][first.element] ?? 0, ends[index][second.element] ?? 0)
        return lengths.0 == lengths.1 ? first.offset < second.offset : lengths.0 > lengths.1
      }
      for (_, wrap) in missing {
        step.opens.append(wraps.count)
        open.append(wraps.count)
        wraps.append(wrap)
      }
      steps.append(step)
    }
    steps.append(Step(closes: open.reversed()))
  }
}
