import Foundation

/// Makes pages from a template: conditional sections kept or dropped, variables filled in, everything under new ids. It reads and writes nothing, so a preview is
/// exactly what is made.
public enum TemplateEngine {
  /// `id` gives the new id for each old one. Answers that were not given take the form's defaults, and what is still missing is left empty; checking the answers
  /// is `TemplateForm.problems`.
  public static func instantiate(_ content: TemplateContent, answers: FormAnswers = FormAnswers(), in context: TemplateContext, id: (UUID) -> UUID) -> ContentBundle {
    let form = content.template.form
    let answers = TemplateForm.resolve(form, answers, in: context).answers
    var resolver = TemplateResolver(form: form, answers: answers, context: context)
    let title = title(of: content, answers: answers, with: resolver)
    resolver.title = context.pageTitle ?? title
    var bundle = content.bundle
    for page in content.ownPages {
      guard var filled = bundle.pages[page] else { continue }
      filled = fill(filled, columns: columns(of: filled, in: content), with: resolver)
      if page == content.template.root { filled.page.title = title }
      bundle.pages[page] = filled
    }
    return copy(bundle, at: context.madeAt, id: id)
  }

  /// The same content under new ids with nothing filled in: a page as if it had just been made, and rules that repeat paused until the owner wants them.
  static func copy(_ bundle: ContentBundle, at millis: Int64, id: (UUID) -> UUID) -> ContentBundle {
    var bundle = bundle
    for (page, content) in bundle.pages {
      var fresh = content.page.copy(id: page, createdAt: millis)
      fresh.isLocked = false
      fresh.favorite = nil
      fresh.trashedAt = nil
      bundle.pages[page]?.page = fresh
    }
    for index in bundle.templates.indices { bundle.templates[index].recurrence?.isPaused = true }
    return bundle.renamed(BundleIDs(renaming: bundle, id))
  }

  private static func title(of content: TemplateContent, answers: FormAnswers, with resolver: TemplateResolver) -> String {
    let title = content.bundle.pages[content.template.root]?.page.title ?? ""
    let answer = TemplateFiller.line(answers[FormKey.title]?.value.text(in: resolver.context.language) ?? "")
    if !answer.isEmpty, !names(in: title).contains(FormKey.title) { return answer }
    return TemplateFiller(language: resolver.context.language, value: resolver.value(of:)).fillTitle(title)
  }

  /// The names of the variables a text uses.
  static func names(in text: String) -> Set<String> {
    Set(
      VariableToken.tokens(in: Array(text.utf16)).compactMap { token in
        guard case .variable(let body) = token.kind else { return nil }
        return TemplateVariable(body)?.name
      })
  }

  /// The database a page's cells belong to: the one it is a row of or, for the template's own page, the one the template makes rows for.
  private static func columns(of page: PageContent, in content: TemplateContent) -> DatabaseContent? {
    if case .database(let database) = page.page.place.container { return content.bundle.pages[database]?.database }
    return page.page.id == content.template.root ? content.rowColumns : nil
  }

  static func fill(_ content: PageContent, columns: DatabaseContent?, with resolver: TemplateResolver) -> PageContent {
    let filler = TemplateFiller(language: resolver.context.language, value: resolver.value(of:))
    var filled = content
    filled.page.title = filler.fillTitle(content.page.title)
    filled.page.summary = filler.fill(content.page.summary)
    filled.blocks = BlockTree(content.blocks.page, sections(content.blocks.branches, with: resolver, filler))
    let properties = Dictionary((columns?.properties ?? []).map { ($0.id, $0) }) { first, _ in first }
    filled.cells = content.cells.reduce(into: [:]) { cells, cell in
      cells[cell.key] = filler.fill(cell.value, of: properties[cell.key], options: columns?.options ?? [])
    }
    return filled
  }

  /// The blocks of a kept section take the section's place.
  private static func sections(_ branches: [BlockBranch], with resolver: TemplateResolver, _ filler: TemplateFiller) -> [BlockBranch] {
    branches.flatMap { branch in
      guard branch.block.type == .conditional else {
        let children = sections(branch.children, with: resolver, filler)
        // A column keeps a line to write in when its only section goes.
        let isEmptied = branch.block.type == .column && children.isEmpty
        return [BlockBranch(filler.fill(branch.block), isEmptied ? branch.children.prefix(1).map { BlockBranch(Block(id: $0.block.id)) } : children)]
      }
      return resolver.holds(branch.block.attributes.condition) ? sections(branch.children, with: resolver, filler) : []
    }
  }
}
