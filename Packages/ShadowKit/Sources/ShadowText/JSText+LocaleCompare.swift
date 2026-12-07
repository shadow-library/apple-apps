import Foundation

private let collationLocale = Locale(identifier: "en_US")

extension JSText {
  public static func localePrecedes(_ left: String, _ right: String) -> Bool {
    switch left.compare(right, options: [], range: nil, locale: collationLocale) {
    case .orderedAscending: true
    case .orderedDescending: false
    case .orderedSame: codeUnitPrecedes(left, right)
    }
  }
}
