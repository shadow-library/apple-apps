import Foundation

/// The languages a code block can be labelled with. The label is written into exports; the code itself is shown plain.
nonisolated enum CodeLanguages {
  struct Language: Hashable, Identifiable {
    let id: String
    let name: String
  }

  static let all: [Language] = [
    Language(id: "bash", name: "Bash"), Language(id: "c", name: "C"), Language(id: "cpp", name: "C++"), Language(id: "csharp", name: "C#"),
    Language(id: "css", name: "CSS"), Language(id: "dart", name: "Dart"), Language(id: "diff", name: "Diff"), Language(id: "dockerfile", name: "Dockerfile"),
    Language(id: "elixir", name: "Elixir"), Language(id: "go", name: "Go"), Language(id: "graphql", name: "GraphQL"), Language(id: "haskell", name: "Haskell"),
    Language(id: "html", name: "HTML"), Language(id: "java", name: "Java"), Language(id: "javascript", name: "JavaScript"), Language(id: "json", name: "JSON"),
    Language(id: "kotlin", name: "Kotlin"), Language(id: "latex", name: "LaTeX"), Language(id: "lua", name: "Lua"), Language(id: "makefile", name: "Makefile"),
    Language(id: "markdown", name: "Markdown"), Language(id: "objectivec", name: "Objective-C"), Language(id: "perl", name: "Perl"), Language(id: "php", name: "PHP"),
    Language(id: "powershell", name: "PowerShell"), Language(id: "python", name: "Python"), Language(id: "r", name: "R"), Language(id: "ruby", name: "Ruby"),
    Language(id: "rust", name: "Rust"), Language(id: "scala", name: "Scala"), Language(id: "sql", name: "SQL"), Language(id: "swift", name: "Swift"),
    Language(id: "toml", name: "TOML"), Language(id: "typescript", name: "TypeScript"), Language(id: "xml", name: "XML"), Language(id: "yaml", name: "YAML"),
  ]

  /// A language written into the block elsewhere is shown as it is.
  static func name(of id: String?) -> String {
    guard let id, !id.isEmpty else { return String(localized: "Plain Text", table: "Blocks") }
    return all.first { $0.id == id.lowercased() }?.name ?? id
  }
}
