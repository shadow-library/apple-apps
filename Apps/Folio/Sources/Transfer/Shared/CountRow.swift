import SwiftUI

/// How many there are of something, in a list or form; nothing when there are none.
struct CountRow: View {
  let number: Int
  let label: Text

  init(_ number: Int, _ label: Text) {
    self.number = number
    self.label = label
  }

  var body: some View {
    if number > 0 {
      LabeledContent {
        Text(number, format: .number)
      } label: {
        label
      }
    }
  }
}
