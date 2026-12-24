import ShadowCore

/// A template with a question of every type and sections that depend on the answers, one that repeats but is paused, so that no page appears by itself while a flow
/// runs, and a reusable block.
extension UITestBuilder {
  mutating func addTemplates(on today: CivilDate) {
    let ranks = Rank.between(nil, nil, count: 3) ?? []
    addVisitNotes(ranks[0])
    addWeeklyReview(ranks[1], from: today)
    addContactDetails(ranks[2])
  }

  private mutating func addVisitNotes(_ rank: Rank) {
    let places = ["At our house", "By phone"]
    let form = [
      FormField(key: "title", label: "What is the visit about?", required: true),
      FormField(key: "visit_date", label: "When is it?", type: .date, required: true, defaultText: "{{today}}"),
      FormField(key: "place", label: "Where is it?", type: .choice, choices: places, defaultText: places[0]),
      FormField(key: "guests", label: "How many people come?", type: .number, defaultText: "2"),
      FormField(key: "topics", label: "What should be talked about?", type: .longText, help: "One topic to a line"),
      FormField(key: "follow_up", label: "Is there something to do afterwards?", type: .toggle),
    ]
    let template = TemplateRecord(
      id: scenario.id("visit-notes"), variant: .page, root: scenario.id("visit-notes"), name: "Visit Notes", icon: .symbol("person.2", .blue),
      summary: "Asks who comes and when, and adds the parts that fit.", form: form, rank: rank)
    let body = body("visit-notes")
    add(
      template, titled: "{{title}}",
      [
        body.block("when", .paragraph, .bold("When: ") + "{{visit_date}}"),
        body.block("topics", .paragraph, .bold("Topics: ") + "{{topics|default:Nothing yet}}"),
        body.block(
          "at-home", .conditional, .empty,
          [body.block("at-home.heading", .heading2, "Before they come"), body.block("at-home.chairs", .todo, "Set out {{guests}} chairs")]
        ) { $0.condition = TemplateCondition(key: "place", .equals, places[0]) },
        body.block("notes", .heading2, "Notes"),
        body.block("notes.first", .bulleted),
        body.block(
          "afterwards", .conditional, .empty,
          [body.block("afterwards.heading", .heading2, "Afterwards"), body.block("afterwards.thanks", .todo, "Write a thank-you note by {{visit_date:+3d}}")]
        ) { $0.condition = TemplateCondition(key: "follow_up", .isAnswered) },
      ])
  }

  private mutating func addWeeklyReview(_ rank: Rank, from today: CivilDate) {
    let template = TemplateRecord(
      id: scenario.id("weekly-review"), variant: .page, root: scenario.id("weekly-review"), name: "Weekly Review", icon: .symbol("arrow.triangle.2.circlepath", .teal),
      summary: "Every Monday, in Projects.", recurrence: RecurrenceRule(.weekly, weekdays: [1], start: today.adding(days: -14), isPaused: true),
      destination: scenario.id("projects"), rank: rank)
    let body = body("weekly-review")
    add(
      template, titled: "Week {{week}}",
      [
        body.block("went-well", .heading2, "What went well"),
        body.block("went-well.first", .bulleted),
        body.block("next", .heading2, "Next week"),
        body.block("next.first", .todo),
      ])
  }

  private mutating func addContactDetails(_ rank: Rank) {
    let template = TemplateRecord(
      id: scenario.id("contact-details"), variant: .block, root: scenario.id("contact-details"), name: "Contact Details", icon: .symbol("phone", .orange), rank: rank)
    let body = body("contact-details")
    add(
      template, titled: "Contact Details",
      [
        body.block("phone", .paragraph, .bold("Front desk: ") + "+1 555 0100"),
        body.block("hours", .paragraph, "Weekdays from nine to five"),
      ])
  }
}
