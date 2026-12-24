/// The elements this reader knows. Any other keeps its words and means nothing.
enum HTMLTag: String, CaseIterable {
  case a, abbr, address, area, article, aside, audio, b, base, big, blockquote, body, br, button, caption, center, cite, code, col, colgroup, data, dd, del, details, dfn, dialog
  case dir, div, dl, dt, em, embed, fieldset, figcaption, figure, font, footer, form, h1, h2, h3, h4, h5, h6, head, header, hgroup, hr, html, i, iframe, img, input, ins, kbd, label
  case legend, li, link, main, map, mark, math, menu, meta, nav, nobr, noscript, object, ol, option, output, p, param, picture, pre, progress, q, rp, rt, ruby, s, samp, script
  case search, section, select, small, source, span, strike, strong, style, sub, summary, sup, svg, table, tbody, td, template, textarea, tfoot, th, thead, time, title, tr, track
  case tt, u, ul, `var`, video, wbr
  case other

  init(name: String) { self = Self.names[name] ?? .other }

  private static let names = Dictionary(uniqueKeysWithValues: allCases.filter { $0 != .other }.map { ($0.rawValue, $0) })

  /// Elements within a line of text.
  var isInline: Bool {
    switch self {
    case .a, .abbr, .b, .big, .br, .cite, .code, .data, .del, .dfn, .em, .font, .i, .img, .ins, .kbd, .label, .mark, .nobr, .output, .q, .ruby, .rt, .rp, .s, .samp, .small, .span,
      .strike, .strong, .sub, .sup, .time, .tt, .u, .var, .wbr:
      true
    default: false
    }
  }

  /// Styles that go on after the block they were opened in, until their own end tag.
  var isFormatting: Bool {
    switch self {
    case .a, .b, .big, .code, .em, .font, .i, .nobr, .s, .small, .strike, .strong, .tt, .u: true
    default: false
    }
  }

  var isVoid: Bool {
    switch self {
    case .area, .base, .br, .col, .embed, .hr, .img, .input, .link, .meta, .param, .source, .track, .wbr: true
    default: false
    }
  }

  /// Elements whose content is no text of the document.
  var isHidden: Bool {
    switch self {
    case .script, .style, .template, .noscript, .svg, .math, .object, .select, .audio, .video, .iframe, .textarea, .rp, .title: true
    default: false
    }
  }

  /// Elements whose content is read as characters up to their end tag, tags in it included.
  var holdsRawText: Bool {
    switch self {
    case .script, .style, .iframe, .noscript, .textarea, .title: true
    default: false
    }
  }

  var headingLevel: Int? {
    switch self {
    case .h1: 1
    case .h2: 2
    case .h3, .h4, .h5, .h6: 3
    default: nil
    }
  }

  /// Whether starting the element ends an open paragraph.
  var endsParagraph: Bool {
    switch self {
    case .address, .article, .aside, .blockquote, .center, .dd, .details, .dialog, .dir, .div, .dl, .dt, .fieldset, .figcaption, .figure, .footer, .form, .h1, .h2, .h3, .h4, .h5,
      .h6, .header, .hgroup, .hr, .li, .main, .menu, .nav, .ol, .p, .pre, .search, .section, .summary, .table, .ul:
      true
    default: false
    }
  }

  /// Elements an implied end never reaches out of.
  var isScope: Bool {
    switch self {
    case .td, .th, .caption, .table, .html, .button, .figure, .details, .summary: true
    default: false
    }
  }
}
