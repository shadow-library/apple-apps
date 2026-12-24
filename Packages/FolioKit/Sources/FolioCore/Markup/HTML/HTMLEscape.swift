enum HTMLEscape {
  static func text(_ text: String) -> String { escaped(text, isAttribute: false) }
  static func attribute(_ text: String) -> String { escaped(text, isAttribute: true) }

  private static func escaped(_ text: String, isAttribute: Bool) -> String {
    var result = [UInt8]()
    result.reserveCapacity(text.utf8.count + 16)
    for byte in text.utf8 {
      switch byte {
      case UInt8(ascii: "&"): result += Array("&amp;".utf8)
      case UInt8(ascii: "<"): result += Array("&lt;".utf8)
      case UInt8(ascii: ">"): result += Array("&gt;".utf8)
      case UInt8(ascii: "\"") where isAttribute: result += Array("&quot;".utf8)
      case MarkupByte.newline where isAttribute: result += Array("&#10;".utf8)
      // Control characters have no place in HTML, not even as references.
      case 0..<9, 11, 12, 14..<32, 127: continue
      default: result.append(byte)
      }
    }
    return String(decoding: result, as: UTF8.self)
  }
}
