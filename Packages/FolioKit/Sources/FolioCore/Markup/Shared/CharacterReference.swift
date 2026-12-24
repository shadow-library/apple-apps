import Foundation

/// The named and numeric character references of HTML that Markdown shares. The table holds the names of HTML 4 and the common ones of HTML 5; a name it does not
/// know stays in the text as it is written.
enum CharacterReference {
  /// Reads the reference that starts at an ampersand. `lenient` also takes the few old names browsers accept without their semicolon.
  static func read(at start: Int, in bytes: [UInt8], limit: Int, lenient: Bool = false) -> (text: String, end: Int)? {
    var index = start + 1
    guard index < limit else { return nil }
    if bytes[index] == UInt8(ascii: "#") {
      index += 1
      let isHex = index < limit && bytes[index] | 0x20 == UInt8(ascii: "x")
      if isHex { index += 1 }
      let first = index
      var value: UInt32 = 0
      while index < limit, index - first < 8, let digit = digit(bytes[index], isHex: isHex) {
        value = min(value * (isHex ? 16 : 10) + digit, 0x11_0000)
        index += 1
      }
      guard index > first, index < limit ? bytes[index] == UInt8(ascii: ";") || lenient : lenient else { return nil }
      return (character(value), index < limit && bytes[index] == UInt8(ascii: ";") ? index + 1 : index)
    }
    let first = index
    while index < limit, index - first < 32, MarkupByte.isAlphanumeric(bytes[index]) { index += 1 }
    guard index > first else { return nil }
    if index < limit, bytes[index] == UInt8(ascii: ";") { return named[bytes.text(first..<index)].map { ($0, index + 1) } }
    guard lenient, index >= limit || bytes[index] != UInt8(ascii: "=") else { return nil }
    let name = bytes.text(first..<index)
    return oldNames.contains(name) ? named[name].map { ($0, index) } : nil
  }

  /// Undoes every reference of a text, as in an attribute's value.
  static func decoded(_ bytes: [UInt8], _ range: Range<Int>, lenient: Bool = false) -> String {
    guard bytes[range].contains(UInt8(ascii: "&")) else { return bytes.text(range) }
    var result = ""
    var start = range.lowerBound
    var index = start
    while index < range.upperBound {
      guard bytes[index] == UInt8(ascii: "&"), let reference = read(at: index, in: bytes, limit: range.upperBound, lenient: lenient) else {
        index += 1
        continue
      }
      result += bytes.text(start..<index) + reference.text
      index = reference.end
      start = index
    }
    return result + bytes.text(start..<range.upperBound)
  }

  private static func digit(_ byte: UInt8, isHex: Bool) -> UInt32? {
    if MarkupByte.isDigit(byte) { return UInt32(byte - UInt8(ascii: "0")) }
    let lowered = byte | 0x20
    return isHex && lowered >= UInt8(ascii: "a") && lowered <= UInt8(ascii: "f") ? UInt32(lowered - UInt8(ascii: "a")) + 10 : nil
  }

  /// Numbers from 128 to 159 mean the Windows characters there, as every browser reads them.
  private static func character(_ value: UInt32) -> String {
    if value >= 0x80, value < 0xA0 { return String(windows[Int(value) - 0x80]) }
    guard value != 0, let scalar = Unicode.Scalar(value) else { return "\u{FFFD}" }
    return String(Character(scalar))
  }

  static let windows: [Character] = Array("€\u{81}‚ƒ„…†‡ˆ‰Š‹Œ\u{8D}Ž\u{8F}\u{90}‘’“”•–—˜™š›œ\u{9D}žŸ")

  private static let oldNames: Set<String> = ["amp", "lt", "gt", "quot", "nbsp", "copy", "reg", "AMP", "LT", "GT", "QUOT"]

  private static let named: [String: String] = {
    let words = table.split(whereSeparator: \.isWhitespace)
    var names = ["AMP": "&", "LT": "<", "GT": ">", "QUOT": "\""]
    for index in stride(from: 0, to: words.count - 1, by: 2) {
      guard let value = UInt32(words[index + 1], radix: 16), let scalar = Unicode.Scalar(value) else { continue }
      names[String(words[index])] = String(Character(scalar))
    }
    return names
  }()

  private static let table = """
    Tab 9 NewLine a excl 21 quot 22 num 23 dollar 24 percnt 25 amp 26 apos 27 lpar 28 rpar 29 ast 2a midast 2a plus 2b comma 2c period 2e sol 2f colon 3a semi 3b lt 3c equals
    3d gt 3e quest 3f commat 40 lbrack 5b lsqb 5b bsol 5c rbrack 5d rsqb 5d Hat 5e lowbar 5f grave 60 lbrace 7b lcub 7b verbar 7c vert 7c rbrace 7d rcub 7d NonBreakingSpace
    a0 nbsp a0 iexcl a1 cent a2 pound a3 curren a4 yen a5 brvbar a6 sect a7 uml a8 copy a9 ordf aa laquo ab not ac shy ad reg ae macr af deg b0 plusmn b1 pm b1 sup2 b2 sup3
    b3 acute b4 micro b5 para b6 centerdot b7 middot b7 cedil b8 sup1 b9 ordm ba raquo bb frac14 bc frac12 bd half bd frac34 be iquest bf Agrave c0 Aacute c1 Acirc c2 Atilde
    c3 Auml c4 Aring c5 AElig c6 Ccedil c7 Egrave c8 Eacute c9 Ecirc ca Euml cb Igrave cc Iacute cd Icirc ce Iuml cf ETH d0 Ntilde d1 Ograve d2 Oacute d3 Ocirc d4 Otilde d5
    Ouml d6 times d7 Oslash d8 Ugrave d9 Uacute da Ucirc db Uuml dc Yacute dd THORN de szlig df agrave e0 aacute e1 acirc e2 atilde e3 auml e4 aring e5 aelig e6 ccedil e7
    egrave e8 eacute e9 ecirc ea euml eb igrave ec iacute ed icirc ee iuml ef eth f0 ntilde f1 ograve f2 oacute f3 ocirc f4 otilde f5 ouml f6 div f7 divide f7 oslash f8
    ugrave f9 uacute fa ucirc fb uuml fc yacute fd thorn fe yuml ff Amacr 100 amacr 101 Abreve 102 abreve 103 Aogon 104 aogon 105 Cacute 106 cacute 107 Ccaron 10c ccaron 10d
    Dcaron 10e dcaron 10f Dstrok 110 dstrok 111 Emacr 112 emacr 113 Eogon 118 eogon 119 Ecaron 11a ecaron 11b Gbreve 11e gbreve 11f Hstrok 126 hstrok 127 Imacr 12a imacr 12b
    Idot 130 imath 131 inodot 131 Lstrok 141 lstrok 142 Nacute 143 nacute 144 Ncaron 147 ncaron 148 Omacr 14c omacr 14d Odblac 150 odblac 151 OElig 152 oelig 153 Rcaron 158
    rcaron 159 Sacute 15a sacute 15b Scedil 15e scedil 15f Scaron 160 scaron 161 Tcaron 164 tcaron 165 Umacr 16a umacr 16b Uring 16e uring 16f Udblac 170 udblac 171 Yuml 178
    Zacute 179 zacute 17a Zdot 17b zdot 17c Zcaron 17d zcaron 17e fnof 192 circ 2c6 caron 2c7 breve 2d8 dot 2d9 ring 2da ogon 2db tilde 2dc dblac 2dd Alpha 391 Beta 392 Gamma
    393 Delta 394 Epsilon 395 Zeta 396 Eta 397 Theta 398 Iota 399 Kappa 39a Lambda 39b Mu 39c Nu 39d Xi 39e Omicron 39f Pi 3a0 Rho 3a1 Sigma 3a3 Tau 3a4 Upsilon 3a5 Phi 3a6
    Chi 3a7 Psi 3a8 Omega 3a9 alpha 3b1 beta 3b2 gamma 3b3 delta 3b4 epsilon 3b5 zeta 3b6 eta 3b7 theta 3b8 iota 3b9 kappa 3ba lambda 3bb mu 3bc nu 3bd xi 3be omicron 3bf pi
    3c0 rho 3c1 sigmaf 3c2 sigma 3c3 tau 3c4 upsilon 3c5 phi 3c6 chi 3c7 psi 3c8 omega 3c9 thetasym 3d1 upsih 3d2 piv 3d6 ensp 2002 emsp 2003 emsp13 2004 emsp14 2005 numsp
    2007 puncsp 2008 thinsp 2009 VeryThinSpace 200a hairsp 200a ZeroWidthSpace 200b zwnj 200c zwj 200d lrm 200e rlm 200f dash 2010 hyphen 2010 ndash 2013 mdash 2014 horbar
    2015 lsquo 2018 rsquo 2019 lsquor 201a sbquo 201a ldquo 201c rdquo 201d bdquo 201e ldquor 201e dagger 2020 Dagger 2021 bull 2022 bullet 2022 nldr 2025 hellip 2026 mldr
    2026 permil 2030 prime 2032 Prime 2033 lsaquo 2039 rsaquo 203a oline 203e frasl 2044 NoBreak 2060 euro 20ac image 2111 copysr 2117 weierp 2118 real 211c trade 2122
    alefsym 2135 frac13 2153 frac23 2154 frac15 2155 frac18 215b larr 2190 uarr 2191 rarr 2192 darr 2193 harr 2194 nwarr 2196 nearr 2197 searr 2198 swarr 2199 map 21a6 crarr
    21b5 lArr 21d0 uArr 21d1 rArr 21d2 dArr 21d3 hArr 21d4 vArr 21d5 forall 2200 part 2202 exist 2203 empty 2205 emptyset 2205 varnothing 2205 nabla 2207 isin 2208 notin 2209
    ni 220b prod 220f sum 2211 minus 2212 mp 2213 lowast 2217 radic 221a prop 221d infin 221e ang 2220 and 2227 or 2228 cap 2229 cup 222a int 222b there4 2234 sim 223c cong
    2245 approx 2248 asymp 2248 ne 2260 equiv 2261 le 2264 leq 2264 ge 2265 geq 2265 sub 2282 sup 2283 nsub 2284 sube 2286 supe 2287 oplus 2295 otimes 2297 perp 22a5 sdot
    22c5 lceil 2308 rceil 2309 lfloor 230a rfloor 230b telrec 2315 target 2316 lang 2329 rang 232a boxh 2500 boxv 2502 block 2588 blk14 2591 squ 25a1 square 25a1 utri 25b5
    rtri 25b9 dtri 25bf ltri 25c3 loz 25ca bigstar 2605 starf 2605 star 2606 phone 260e female 2640 male 2642 spades 2660 clubs 2663 hearts 2665 diams 2666 sung 266a flat
    266d natural 266e sharp 266f check 2713 checkmark 2713 cross 2717
    """
}
