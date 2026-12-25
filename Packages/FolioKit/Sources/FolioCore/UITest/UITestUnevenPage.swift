import Foundation

/// The one page of the `uneven` scenario, `house-book`: lines, pictures, tables and code in turns, some of them higher than a phone's screen, which a lazy stack can
/// only guess at before it has drawn them. Its few headings fit into an outline without scrolling, and the last of them, `house-book.repairs`, is many screens down.
enum UITestUnevenPage {
  private static let rooms = ["Cellar", "Kitchen", "Hall", "Attic", "Roof"]
  private static let sentences = [
    "The walls were damp when we moved in, and it took two summers until they were dry enough to paint.",
    "Behind the old cupboard is a pipe that nobody could explain, so it is marked on the plan and left alone.",
    "The floor was sanded once and oiled twice, and it wants another coat every other year.",
  ]

  static func content(_ files: UITestFiles) -> UITestContent {
    var builder = UITestBuilder(.uneven)
    let body = builder.body("house-book")
    let opening = [body.block("intro", .paragraph, "The north wall was painted"), body.block("plan", .file) { $0.file = files.list }]
    let ending = [
      body.block("repairs", .heading2, "Repairs"), body.block("repairs.gutter", .todo, "Clean the gutter"),
      body.block("repairs.note", .paragraph, "Nothing else is broken at the moment."),
    ]
    let middle = rooms.enumerated().flatMap { index, room in section(room, number: index + 1, files.picture, on: body) }
    builder.add("house-book", "House Book", .symbol("book", .brown), madeAt: 90, editedAt: 4, opening + middle + ending)
    return UITestContent(bundle: builder.bundle, settings: SettingsRecord(name: "Uneven Workspace", weekStart: 1, starterAdded: true))
  }

  /// `house-book.cellar`, `house-book.cellar.story` and so on. No two sections are of one height.
  private static func section(_ room: String, number: Int, _ picture: FileReference, on body: UITestBody) -> [BlockBranch] {
    let name = room.lowercased()
    let story = (0..<number * 3).map { sentences[$0 % sentences.count] }.joined(separator: " ")
    let readings = (1...number * 8).map { "\(name).reading(\($0))" }.joined(separator: "\n")
    let paints: [[RichText]] = [["Coat", "Color"]] + (1...(6 - number) * 3).map { [RichText("\($0)"), "White"] }
    return [
      body.block(name, .heading2, RichText(room)),
      body.block("\(name).story", .paragraph, RichText(story)),
      body.block("\(name).picture", .image) { attributes in
        attributes.file = picture
        attributes.widthPermille = number * 200
      },
      body.block("\(name).check", .todo, RichText("Check the \(name) in spring")),
      body.block("\(name).readings", .code, RichText(readings)) { $0.language = "swift" },
      body.block("\(name).line", .divider),
      body.table("\(name).paints", paints),
      body.block("\(name).note", .paragraph, RichText("Photos of the \(name) are in the folder.")),
    ]
  }
}
