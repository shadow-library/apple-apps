import Foundation

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

nonisolated extension NSMutableAttributedString {
  /// Becomes another text by replacing only the stretch that differs, so that the rest keeps its layout and what the system knows about it.
  func become(_ new: NSAttributedString) {
    let change = TextStretch(from: string, to: new.string)
    beginEditing()
    if !change.old.isEmpty || !change.new.isEmpty { replaceCharacters(in: NSRange(change.old), with: new.attributedSubstring(from: NSRange(change.new))) }
    var start = 0
    while start < new.length {
      var (ours, theirs) = (NSRange(), NSRange())
      let rest = NSRange(location: start, length: new.length - start)
      let wanted = new.attributes(at: start, longestEffectiveRange: &theirs, in: rest)
      let held = attributes(at: start, longestEffectiveRange: &ours, in: rest)
      let shared = NSRange(location: start, length: min(theirs.upperBound, ours.upperBound) - start)
      if !(held as NSDictionary).isEqual(to: wanted) { setAttributes(wanted, range: shared) }
      start = shared.upperBound
    }
    endEditing()
  }
}

/// The one stretch in which two texts differ, never cutting a character in two.
nonisolated struct TextStretch: Equatable {
  let old: Range<Int>
  let new: Range<Int>

  init(from old: String, to new: String) {
    let (before, after) = (Array(old.utf16), Array(new.utf16))
    let shortest = min(before.count, after.count)
    var head = 0
    while head < shortest, before[head] == after[head] { head += 1 }
    if head > 0, UTF16.isLeadSurrogate(before[head - 1]) { head -= 1 }
    var tail = 0
    while tail < shortest - head, before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
    if tail > 0, UTF16.isTrailSurrogate(before[before.count - tail]) { tail -= 1 }
    self.old = head..<before.count - tail
    self.new = head..<after.count - tail
  }
}
