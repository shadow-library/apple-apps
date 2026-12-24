import ShadowDesignSystem
import SwiftUI

/// What the app says wherever a newer version of it wrote something this one cannot read.
nonisolated enum NewerVersion {
  static let symbol = "questionmark.square.dashed"
  /// Stands where the value itself would.
  static var name: LocalizedStringResource { LocalizedStringResource("Made by a newer version", table: "Shared") }
  static var note: LocalizedStringResource {
    LocalizedStringResource("A newer version of Shadow Folio made this. It stays as it is. Update the app to use it.", table: "Shared")
  }
}

/// Says it where there is room, with what it means for the screen it stands on.
struct NewerNote: View {
  var consequence: Text?

  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(NewerVersion.note)
        consequence
      }
      .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: NewerVersion.symbol)
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(SharedAccessibilityID.newerNote)
  }
}

/// The checked line of a menu whose stored choice is none of those it offers. It cannot be chosen.
struct NewerMenuChoice: View {
  var body: some View {
    ShadowMenuChoice(isSelected: true, identifier: SharedAccessibilityID.newerChoice) {
    } title: {
      Text(NewerVersion.name)
    }
    .disabled(true)
  }
}

/// The selection of a picker whose stored choice can be one that only a newer version knows. That has a line of its own for as long as it is stored, so that whatever
/// the owner takes is a choice of theirs, the one this version falls back to included.
nonisolated enum StoredPick<Value: Hashable>: Hashable {
  case known(Value)
  case newer

  init(_ value: Value, isNewer: Bool) { self = isNewer ? .newer : .known(value) }

  /// Nil for the line of the newer version, which chooses nothing.
  var choice: Value? { if case .known(let value) = self { value } else { nil } }

  @MainActor @ViewBuilder
  static func line(_ isNewer: Bool) -> some View {
    if isNewer { Text(NewerVersion.name).tag(Self.newer) }
  }
}

extension Binding {
  init<Choice>(_ value: Choice, isNewer: Bool, set: @escaping (Choice) -> Void) where Value == StoredPick<Choice> {
    self.init(get: { StoredPick(value, isNewer: isNewer) }, set: { if let choice = $0.choice { set(choice) } })
  }
}

/// What an editor holds until it is saved, in the place of something stored that can be one only a newer version can read. That stays for as long as nothing is chosen,
/// and to choose nothing in its place is a choice too.
nonisolated struct StoredDraft<Value: Hashable>: Hashable {
  private(set) var isNewer: Bool
  var value: Value? {
    didSet { isNewer = false }
  }

  init(_ value: Value?, isNewer: Bool) {
    self.isNewer = isNewer
    self.value = value
  }
}
