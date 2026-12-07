import ShadowCore
import ShadowText

enum DisclosureError: ShadowError, Equatable {
  case pattern(JSRegexError)
  case leakFindingCycle

  var code: String {
    switch self {
    case .pattern: "disclosure.pattern"
    case .leakFindingCycle: "disclosure.leak-finding-cycle"
    }
  }

  var errorDescription: String? {
    switch self {
    case .pattern(let error): "A withheld passage could not be turned into a pattern: \(error.errorDescription ?? error.code)"
    case .leakFindingCycle: "A writer note quotes a knowledge-leak finding that leads back to itself."
    }
  }
}
