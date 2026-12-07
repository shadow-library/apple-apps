import ShadowCore
import ShadowText

private let segmentBreak = builtInPattern(#"[.!?;\n]+|"\s*,\s*""#)

func findHardLine(_ texts: [String], scope: HardLineScope = .supplied, lexicon: HardLineLexicon = .standard) -> HardLineRule? {
  let pairing = scope == .supplied ? lexicon.sexual : lexicon.explicit
  for text in texts {
    if lexicon.standalone.contains(where: { $0.test(text, whenExhausted: true) }) { return .standaloneTerm }
    for segment in text.jsSplit(segmentBreak)
    where lexicon.minor.contains(where: { $0.test(segment, whenExhausted: true) }) && pairing.contains(where: { $0.test(segment, whenExhausted: true) }) {
      return scope == .supplied ? .minorWithSexualContent : .minorWithExplicitAct
    }
  }
  return nil
}

func screenTexts(_ items: [ScreenedText], lexicon: HardLineLexicon = .standard) -> HardLineHit? {
  for item in items {
    if let rule = findHardLine([item.text], scope: item.scope, lexicon: lexicon) { return HardLineHit(rule: rule, source: item.source, sourceRefs: item.sourceRefs ?? []) }
  }
  return nil
}

func hardLineError(_ hit: HardLineHit) -> HardLineError {
  .declined(source: hit.source, rule: hit.rule, sourceRefs: hit.sourceRefs)
}

func isHardLineRefusal(_ error: (any Error)?) -> Bool {
  (error as? any ShadowError)?.code == "AI_015"
}
