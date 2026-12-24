import Foundation
import ShadowCore

/// The household of the `workspace` scenario. Flows find things by the keys and texts here, so content for a new flow comes under a new key and leaves the rest alone.
struct UITestWorkspace {
  private static let hour: TimeInterval = 3600

  private var builder = UITestBuilder(.workspace)
  private let files: UITestFiles
  private let today = FolioUITestScenario.today
  private var versions = [UITestContent.Version]()

  private init(_ files: UITestFiles) {
    self.files = files
  }

  static func content(_ files: UITestFiles) -> UITestContent {
    var workspace = UITestWorkspace(files)
    workspace.addTags()
    workspace.addHome()
    workspace.addProjects()
    workspace.addTripPlan()
    workspace.addShoppingList()
    workspace.addHouseRules()
    workspace.addEveryBlock()
    workspace.builder.addDatabases(files, on: workspace.today)
    workspace.addTrash()
    workspace.builder.addTemplates(on: workspace.today)
    return UITestContent(
      bundle: workspace.builder.bundle, settings: SettingsRecord(name: "Willow House", icon: .symbol("house", .green), weekStart: 1, starterAdded: true),
      versions: workspace.versions, conflicts: [workspace.conflict])
  }

  private mutating func addTags() {
    builder.addTag("planning", .blue)
    builder.addTag("outdoors", .green)
    builder.addTag("someday", .gray)
  }

  private mutating func addHome() {
    let body = builder.body("home")
    let gate = today.adding(days: 5)
    builder.add(
      "home", "Home", .symbol("house", .blue), madeAt: 60, editedAt: 2,
      [
        body.block(
          "intro", .paragraph,
          "The garden is planned in " + body.mention("garden-redesign", "Garden Redesign") + ", and everything to do is in " + body.mention("tasks", "Tasks") + "."),
        body.block("week", .heading2, "This week"),
        body.block("water", .todo, "Water the herbs", checked: true),
        body.block("order", .todo, "Order the plants", [body.block("delivery", .todo, "Ask about delivery")]),
        body.block("gate", .callout, "The gate code changes on " + body.date(gate, "June 20")) { attributes in
          attributes.icon = .symbol("lock", .orange)
          attributes.color = .orange
        },
        body.link("trip", to: "trip-plan"),
        body.block("tasks", .heading2, "Still to do"),
        body.view("open-tasks", "list", of: "tasks"),
      ]
    ) { $0.favorite = Rank.first }
  }

  private mutating func addProjects() {
    builder.add("projects", "Projects", .symbol("folder", .teal), variant: .folder, madeAt: 59, editedAt: 59 * 24)
    addGarden()
    builder.add("archive", "Archive", .symbol("archivebox", .gray), variant: .folder, in: builder.inside("projects"), madeAt: 58, editedAt: 58 * 24)
    let fence = builder.body("old-fence")
    builder.add(
      "old-fence", "Old Fence", in: builder.inside("archive"), madeAt: 57, editedAt: 40 * 24,
      [fence.block("done", .paragraph, "Taken down in May. The posts are behind the shed.")], tags: ["outdoors"])
  }

  /// Three levels of pages: one shown by a block of its parent's body, one that is not, and one inside the first.
  private mutating func addGarden() {
    let garden = builder.body("garden-redesign")
    builder.add(
      "garden-redesign", "Garden Redesign", .emoji("🌿"), in: builder.inside("projects"), madeAt: 45, editedAt: 5,
      [
        garden.block("beds", .heading2, "Beds"),
        garden.block("sunny", .bulleted, "Lavender and sage along the sunny wall"),
        garden.block("shade", .bulleted, "Ferns under the maple, see " + garden.mention("shade-corner", "Shade Corner")),
        garden.block("path", .heading2, "Path"),
        garden.block("gravel", .paragraph, "Gravel, edged with the old bricks. Wide enough for the wheelbarrow."),
        garden.link("plants", to: "plant-list"),
      ], tags: ["planning", "outdoors"]
    ) { page in
      page.cover = .color(.green)
      page.summary = "What grows where, and what it costs"
      page.favorite = Rank.between(.first, nil)
    }

    let plants = builder.body("plant-list")
    let block: InlineTarget = .block(builder.scenario.id("garden-redesign"), builder.scenario.id("garden-redesign.beds"))
    builder.add(
      "plant-list", "Plant List", .symbol("leaf", .green), in: builder.inside("garden-redesign"), madeAt: 44, editedAt: 28,
      [
        plants.block("intro", .paragraph, "For the beds described " + RichText("here", InlineStyle(target: block)) + "."),
        plants.block("lavender", .numbered, "Lavender, twelve"),
        plants.block("sage", .numbered, "Sage, six"),
        plants.block("fern", .numbered, "Lady fern, eight"),
      ], tags: ["outdoors"])
    let shade = builder.body("shade-corner")
    builder.add(
      "shade-corner", "Shade Corner", in: builder.inside("plant-list"), madeAt: 40, editedAt: 52,
      [shade.block("note", .paragraph, "Damp until noon. Nothing that needs full sun.")])
    let budget = builder.body("budget-notes")
    builder.add(
      "budget-notes", "Budget Notes", .symbol("dollarsign.circle", .yellow), in: builder.inside("garden-redesign"), madeAt: 42, editedAt: 76,
      [
        budget.block("intro", .paragraph, "Prices from the nursery, without delivery."),
        budget.table("prices", [["Plant", "Count", "Price"], ["Lavender", "12", "$84"], ["Sage", "6", "$36"], ["Lady fern", "8", "$120"]]),
      ])
  }

  /// A page with two versions, one kept by itself and one named, and later edits.
  private mutating func addTripPlan() {
    let body = builder.body("trip-plan")
    let intro = body.block("intro", .paragraph, "Four days by the lake, by train both ways.")
    func day(_ number: Int, _ text: RichText) -> BlockBranch { body.block("day-\(number)", .bulleted, text) }
    func page(_ title: String, editedAt hours: Int, _ blocks: [BlockBranch], in builder: inout UITestBuilder) -> PageContent {
      builder.add("trip-plan", title, .symbol("tram", .purple), madeAt: 12, editedAt: hours, blocks, tags: ["planning"])
    }
    var past = UITestBuilder(.workspace)
    let first = page("Trip", editedAt: 7 * 24, [intro, day(1, "Friday: arrive before dinner")], in: &past)
    let second = page(
      "Trip Plan", editedAt: 3 * 24,
      [intro, day(1, "Friday: arrive before dinner"), day(2, "Saturday: walk to the old mill"), day(3, "Sunday: rent a boat")], in: &past)
    versions = [
      UITestContent.Version(id: builder.scenario.id("trip-plan.automatic"), content: first, reason: .automatic, keptAt: Self.time(hoursAgo: 7 * 24)),
      UITestContent.Version(
        id: builder.scenario.id("trip-plan.named"), content: second, reason: .named, name: "Before booking", keptAt: Self.time(hoursAgo: 3 * 24)),
    ]
    _ = page(
      "Trip Plan", editedAt: 26,
      [
        intro, day(1, "Friday: arrive before lunch"), day(2, "Saturday: walk to the old mill"),
        body.block("map", .callout, "The mill is closed on Mondays") { $0.icon = .symbol("map", .purple) },
        day(4, "Monday: train home at ten"),
      ], in: &builder)
  }

  /// A page with a text another device replaced. It also names a page without linking to it.
  private mutating func addShoppingList() {
    let body = builder.body("shopping-list")
    builder.add(
      "shopping-list", "Shopping List", .symbol("cart", .orange), madeAt: 25, editedAt: 20,
      [
        body.block("milk", .todo, "Oat milk, two cartons"),
        body.block("bread", .todo, "Bread"),
        body.block("twine", .todo, "Twine for the Garden Redesign", checked: true),
      ])
  }

  private var conflict: ConflictRecord {
    ConflictRecord(
      id: builder.scenario.id("shopping-list.milk"), page: builder.scenario.id("shopping-list"), block: builder.scenario.id("shopping-list.milk"),
      text: "Oat milk and a bag of flour", keptAt: UITestBuilder.millis(hoursAgo: 20))
  }

  private mutating func addHouseRules() {
    let body = builder.body("house-rules")
    builder.add(
      "house-rules", "House Rules", .symbol("list.bullet.clipboard", .brown), madeAt: 50, editedAt: 49 * 24,
      [body.block("shoes", .numbered, "Shoes stay at the door"), body.block("kettle", .numbered, "Whoever empties the kettle fills it")]
    ) { $0.isLocked = true }
  }

  private mutating func addTrash() {
    let body = builder.body("old-ideas")
    builder.add(
      "old-ideas", "Old Ideas", .symbol("lightbulb", .yellow), madeAt: 35, editedAt: 30 * 24, [body.block("pond", .paragraph, "A pond, if there is room.")], tags: ["someday"]
    ) { $0.trashedAt = UITestBuilder.millis(hoursAgo: 24) }
  }

  /// One block of every type a page of the owner's can hold, each under a key named after its type.
  private mutating func addEveryBlock() {
    let body = builder.body("every-block")
    builder.add(
      "every-block", "Every Block", .symbol("square.grid.2x2", .pink), madeAt: 10, editedAt: 30,
      [
        body.block("contents", .contents),
        body.block("heading-1", .heading1, "Large heading"),
        body.block("paragraph", .paragraph, styles(body)),
        body.block("heading-2", .heading2, "Medium heading"),
        body.block("bulleted", .bulleted, "A bullet", [body.block("bulleted.nested", .bulleted, "A nested bullet")]),
        body.block("numbered", .numbered, "First"),
        body.block("numbered.second", .numbered, "Second"),
        body.block("todo", .todo, "Not done yet"),
        body.block("todo.done", .todo, "Done already", checked: true),
        body.block("toggle", .toggle, "Folds away", [body.block("toggle.inside", .paragraph, "Shown when the toggle is open.")]),
        body.block("heading-3", .heading3, "Small heading that folds", [body.block("heading-3.inside", .paragraph, "Shown when the heading is open.")]) { $0.isToggleable = true },
        body.block("quote", .quote, "Measure twice, cut once."),
        body.block("callout", .callout, "Worth noticing") { attributes in
          attributes.icon = .symbol("lightbulb", .yellow)
          attributes.color = .yellow
        },
        body.block("code", .code, "let sum = (1...10).reduce(0, +)\nprint(sum)") { $0.language = "swift" },
        body.block("divider", .divider),
        body.block("image", .image) { attributes in
          attributes.file = files.picture
          attributes.caption = "The garden in the evening"
          attributes.widthPermille = 600
        },
        body.block("file", .file) { $0.file = files.list },
        body.block("bookmark", .bookmark) { attributes in
          attributes.url = "https://example.com/garden"
          attributes.linkTitle = "Garden planner"
          attributes.linkSummary = "Draw the beds and count the plants"
        },
        body.table("table", [["Tool", "Where"], ["Spade", "Shed"], ["Ladder", "Cellar"]]),
        body.block(
          "columns", .columns, .empty,
          [
            body.block("columns.left", .column, .empty, [body.block("columns.left.text", .paragraph, "On the left")]),
            body.block("columns.right", .column, .empty, [body.block("columns.right.text", .paragraph, "On the right")]),
          ]),
        body.link("page-link", to: "home"),
        body.view("database-view", "table", of: "people"),
        body.block("synced", .synced) { $0.template = builder.scenario.id("contact-details") },
      ])
  }

  /// A line with every mark, colour, link and mention.
  private func styles(_ body: UITestBody) -> RichText {
    let marks: [(String, InlineStyle)] = [
      ("bold", InlineStyle(marks: .bold)), ("italic", InlineStyle(marks: .italic)), ("underlined", InlineStyle(marks: .underline)),
      ("struck out", InlineStyle(marks: .strikethrough)), ("code", InlineStyle(marks: .code)), ("red", InlineStyle(color: .red)), ("highlighted", InlineStyle(highlight: .yellow)),
      ("a link", InlineStyle(target: .url("https://example.com"))),
    ]
    return marks.reduce("Words can be ") { text, mark in text + RichText(mark.0, mark.1) + ", " } + body.mention("home", "Home") + " and " + body.date(today, "June 15") + "."
  }

  private static func time(hoursAgo hours: Int) -> Date { FolioUITestScenario.now.addingTimeInterval(-hour * Double(hours)) }
}
