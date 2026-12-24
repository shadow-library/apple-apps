extension HTMLWriter {
  /// The looks of every page written here, light and dark, on screen and on paper. The same for all pages, so an export can keep it in one file.
  public static let stylesheet = base + colors + dark + print

  private static let base = """
    :root { color-scheme: light dark; --ink: #1d1d1f; --quiet: #6e6e73; --paper: #ffffff; --line: #d8d8dc; --soft: #f5f5f7; --link: #1f62c4; }
    * { box-sizing: border-box; }
    body { margin: 0; background: var(--paper); color: var(--ink); font: 1rem/1.6 -apple-system, system-ui, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif; }
    main { max-width: 46rem; margin: 0 auto; padding: 2.5rem 1.25rem 5rem; overflow-wrap: break-word; }
    header { margin-bottom: 1.75rem; }
    h1, h2, h3, h4 { line-height: 1.25; margin: 1.8em 0 0.4em; }
    .page-title { font-size: 2.25rem; margin: 0 0 0.3em; }
    h1, .heading-1 { font-size: 1.75rem; }
    h2, .heading-2 { font-size: 1.4rem; }
    h3, .heading-3 { font-size: 1.15rem; }
    p, ul, ol, dl, pre, blockquote, figure, details, aside { margin: 0.5em 0; }
    ul, ol { padding-left: 1.6em; }
    li, li > ul, li > ol { margin: 0.2em 0; }
    ul.to-do-list { list-style: none; padding-left: 0.2em; }
    ul.to-do-list ul, ul.to-do-list ol { margin-left: 1.4em; }
    input[type="checkbox"] { margin: 0 0.35em 0 0; vertical-align: -0.1em; }
    a { color: var(--link); text-underline-offset: 0.15em; }
    hr { border: 0; border-top: 1px solid var(--line); margin: 1.5em 0; }
    blockquote { border-left: 3px solid var(--ink); padding: 0.1em 0 0.1em 1em; }
    code, pre { font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace; font-size: 0.9em; }
    code { background: var(--soft); border-radius: 4px; padding: 0.1em 0.3em; }
    pre { background: var(--soft); border-radius: 8px; padding: 1em; overflow-x: auto; }
    pre code { background: none; padding: 0; font-size: 1em; }
    mark { color: inherit; border-radius: 3px; padding: 0.05em 0.1em; }
    img { max-width: 100%; height: auto; border-radius: 6px; }
    figure > img, figure > a > img { display: block; }
    figcaption, caption { color: var(--quiet); font-size: 0.875rem; margin-top: 0.4em; text-align: left; caption-side: bottom; }
    details > summary { cursor: pointer; }
    details > summary > :is(h1, h2, h3, h4) { display: inline; }
    details > :not(summary), .indented { margin-left: 1.4em; }
    .callout { display: flex; gap: 0.75em; background: var(--soft); border-radius: 8px; padding: 0.9em 1em; }
    .callout > .callout-text { flex: 1; min-width: 0; }
    .callout-text > :first-child { margin-top: 0; }
    .callout-text > :last-child { margin-bottom: 0; }
    .icon:empty { display: none; }
    img.icon { width: 1.5em; height: 1.5em; object-fit: cover; }
    .page-cover-image { display: block; width: 100%; max-height: 16rem; object-fit: cover; margin-bottom: 1.5rem; }
    .page-header-icon { font-size: 3rem; line-height: 1.2; }
    .page-description { color: var(--quiet); font-size: 1.1rem; }
    .columns { display: flex; gap: 1.5rem; }
    .column { flex: 1 1 0; min-width: 0; }
    .column[style] { flex: 0 1 auto; }
    a.bookmark { display: block; border: 1px solid var(--line); border-radius: 8px; padding: 0.75em 1em; color: inherit; text-decoration: none; }
    .bookmark > span { display: block; }
    .bookmark-title { font-weight: 600; }
    .bookmark-description, .bookmark-href { color: var(--quiet); font-size: 0.875rem; }
    .file { border: 1px solid var(--line); border-radius: 8px; padding: 0.6em 1em; }
    .table-scroll { overflow-x: auto; margin: 0.75em 0; }
    table { border-collapse: collapse; font-size: 0.95rem; }
    th, td { border: 1px solid var(--line); padding: 0.4em 0.7em; text-align: left; vertical-align: top; }
    th { background: var(--soft); font-weight: 600; }
    table.properties th, table.properties td { border: 0; background: none; padding: 0.2em 1.2em 0.2em 0; }
    table.properties th { color: var(--quiet); font-weight: 400; }
    .selected-value { background: var(--soft); border-radius: 4px; padding: 0.1em 0.45em; }
    .contents ul { list-style: none; padding: 0; }
    .contents .level-2 { margin-left: 1.2em; }
    .contents .level-3 { margin-left: 2.4em; }
    @media (max-width: 40rem) { .columns { display: block; } .column[style] { width: auto !important; } }

    """

  /// What is nested in a colored line has its own color, or none.
  private static let colors =
    FolioColor.allCases.map { color in
      let shades = HTMLColor.shades(of: color)
      return ".folio-text-\(color) { color: \(shades.text); }\n.folio-mark-\(color), .folio-back-\(color) { background: \(shades.mark); }\n"
    }.joined() + "mark { background: \(HTMLColor.shades(of: .yellow).mark); }\n"
    + "li > :is(ul, ol, p, div, pre, figure, details, aside, blockquote):not([class*=\"folio-text\"]) { color: var(--ink); }\n"

  private static let dark =
    "@media (prefers-color-scheme: dark) {\n"
    + ":root { --ink: #f2f2f4; --quiet: #a1a1a6; --paper: #1c1c1e; --line: #3f3f43; --soft: #2a2a2d; --link: #86b4f7; }\n"
    + FolioColor.allCases.map { color in
      let shades = HTMLColor.shades(of: color)
      return ".folio-text-\(color) { color: \(shades.darkText); }\n.folio-mark-\(color), .folio-back-\(color) { background: \(shades.darkMark); }\n"
    }.joined() + "mark { background: \(HTMLColor.shades(of: .yellow).darkMark); }\n}\n"

  private static let print = """
    @media print {
    :root { color-scheme: light; --ink: #000000; --quiet: #555555; --paper: #ffffff; --line: #bbbbbb; --soft: #f5f5f7; }
    body { font-size: 11pt; }
    main { max-width: none; padding: 0; }
    a { color: inherit; }
    pre { white-space: pre-wrap; }
    h1, h2, h3, h4, summary { break-after: avoid; }
    figure, pre, table, .callout, tr { break-inside: avoid; }
    .table-scroll { overflow: visible; }
    }

    """
}
