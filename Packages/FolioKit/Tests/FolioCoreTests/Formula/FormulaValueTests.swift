import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("Formula values", TestTimeLimit.quick)
struct FormulaValueTests {
  private let sample = FormulaSample.shared

  private func check(_ formula: String, _ expected: String) { #expect(sample.words(formula) == expected, "\(formula)") }

  @Test(arguments: [
    ("1 + 2 * 3", "7"), ("(1 + 2) * 3", "9"), ("10 - 4 - 3", "3"), ("100 / 10 / 5", "2"), ("2 * 7 % 4", "2"), ("7 % 3 * 2", "2"), ("-2 ^ 2", "-4"), ("(-2) ^ 2", "4"),
    ("2 ^ 3 ^ 2", "512"), ("2 ^ -1", "0.5"), ("2 * -3", "-6"), ("- - 2", "2"), ("1 + 1 == 2", "true"), ("not 1 > 2", "true"), ("not true and false", "false"),
    ("not (true and false)", "true"), ("true or false and false", "true"), ("(true or false) and false", "false"), ("false == not true", "true"), ("!true || !false", "true"),
    ("true && !false", "true"), ("1 > 2 ? 3 : 4", "4"), ("true ? 1 : true ? 2 : 3", "1"), ("false ? 1 : false ? 2 : 3", "3"), ("true ? false ? 1 : 2 : 3", "2"),
    ("1 < 2 ? \"a\" + 1 : \"b\"", "a1"), ("true or 1 / 0 > 1", "true"), ("false and 1 / 0 > 1", "false"), ("-3.abs()", "-3"), ("(-3).abs()", "3"), ("2.5.round()", "3"),
    ("[1, 2, 3].map(current * 2).sum() ^ 2", "144"), ("5 \u{2212} 2 \u{D7} 2 \u{F7} 4", "4"), ("1 \u{2264} 2 and 1 \u{2260} 2", "true"), (".5 + 1.", "!unexpected_end"),
    (".5 + 1e2", "100.5"), ("1.5E-2", "0.015"), ("2 /* two */ * /**/ 3", "6"), ("TRUE and True", "true"), ("true AND NOT false", "true"),
  ])
  func shouldFollowPrecedence(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("0.1 + 0.2 == 0.3", "true"), ("-0", "0"), ("0 * -3", "0"), ("-(1 - 1) == 0", "true"), ("round(-0.4)", "0"), ("sqrt(0)", "0"), ("1 / (0 * -1)", "!division_by_zero"),
    ("0.1 + 0.2", "0.3"), ("1 / 3", "0.333333333333333"), ("1 / 3 * 3", "1"), ("2 / 3", "0.666666666666667"), ("1 / 8", "0.125"),
    ("7 / 0", "!division_by_zero"), ("7 % 0", "!division_by_zero"), ("0 ^ -1", "!division_by_zero"), ("0 ^ 0", "1"), ("-7 % 3", "2"), ("7 % -3", "-2"), ("-7 % -3", "-1"),
    ("6 % 3", "0"), ("5.5 % 2", "1.5"), ("0.3 % 0.1", "0"), ("1e39 % 7e-30", "!number_too_large"), ("1e39 * 10", "!number_too_large"), ("-1e39 * 10", "!number_too_large"),
    ("10 ^ 39 > 1", "true"), ("10 ^ 40", "!number_too_large"), ("10 ^ -40", "0"), ("1e-30 * 1e-30", "0"), ("2 ^ 1000000", "!number_too_large"), ("0.5 ^ 1000000", "0"),
    ("0.5 ^ -3", "8"), ("0.5 ^ -1000", "!number_too_large"), ("3 ^ -2 * 9", "1"), ("(-1) ^ 999999999999", "-1"), ("1 ^ 1e30", "1"), ("2 ^ 0.5 == sqrt(2)", "true"),
    ("27 ^ (1 / 3)", "3"), ("4 ^ 1.5", "8"), ("(-8) ^ 0.5", "!no_real_result"), ("1.01 ^ 365", "37.783434332887159"), ("9007199254740993 + 0", "9007199254740993"),
    ("99999999999999999999999999999999999999 + 0 == 99999999999999999999999999999999999999", "true"), ("123456789012345678901234567890 / 3", "41152263004115226300411522630"),
    ("true + 1", "!expects_number"), ("\"3\" * 2", "!expects_number"), ("today() + 1", "!expects_number"), ("[1] + 1", "!expects_number"), ("-\"a\"", "!expects_number"),
  ])
  func shouldCalculateExactly(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("\"a\" + 1", "a1"), ("1 + \"a\"", "1a"), ("1 + 2 + \"a\"", "3a"), ("\"a\" + 1 + 2", "a12"), ("\"a\" + true", "atrue"), ("\"a\" + empty", "a"), ("empty + empty", ""),
    ("\"on \" + today()", "on 2026-03-09"), ("\"at \" + now()", "at 2026-03-09 09:30"), ("\"\" + prop(\"Trip\")", "2026-03-09 10:00 \u{2192} 2026-03-11 18:30"),
    ("\"\" + [1, [2, empty], \"b\"]", "1, 2, b"), ("prop(\"Status\") + \"!\"", "In progress!"), ("prop(\"Colors\") + 1", "Red, Blue1"),
    ("\"\" + prop(\"Related\")", "Website, Book"),
    ("\"\" + prop(\"Tags\")", "home"), ("empty + 1", ""), ("1 - empty", ""), ("empty * empty", ""), ("-empty", ""), ("empty ^ 2", ""), ("prop(\"Nothing\") + 5", ""),
    ("empty(prop(\"Nothing\") + 5)", "true"), ("empty + true", "!expects_number"), ("empty / 0", ""), ("\"\u{E9}\" == \"e\u{301}\"", "true"),
    ("\"\\\"q\\\" \\\\ \\n\\t.\"", "\"q\" \\ \n\t."), ("\u{201C}curly\u{201D} + \"!\"", "curly!"), ("\"\u{1F469}\u{200D}\u{1F467}\" + 1", "\u{1F469}\u{200D}\u{1F467}1"),
  ])
  func shouldJoinTextAndLeaveNothingEmpty(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("1 == 1.0", "true"), ("1 != 2", "true"), ("\"a\" == \"A\"", "false"), ("1 == \"1\"", "!not_comparable"), ("true == 1", "!not_comparable"),
    ("today() == \"2026-03-09\"", "!not_comparable"),
    ("empty == \"\"", "true"), ("empty == []", "true"), ("empty == 0", "false"), ("empty != 0", "true"), ("empty == false", "false"), ("prop(\"Empty text\") == \"\"", "true"),
    ("prop(\"Status\") == \"In progress\"", "true"), ("\"In progress\" != prop(\"Status\")", "false"), ("prop(\"Colors\") == \"Red\"", "false"),
    ("prop(\"Colors\") == [\"Red\", \"Blue\"]", "true"),
    ("prop(\"Project\") == \"Website\"", "true"), ("prop(\"Project\") == first(prop(\"Related\"))", "true"), ("prop(\"Project\") == prop(\"Related\")", "false"),
    ("prop(\"Tags\") == \"home\"", "true"),
    ("[1, 2] == [1, 2]", "true"), ("[1, 2] == [2, 1]", "false"), ("[1] == 1", "!not_comparable"), ("[1] == [\"1\"]", "false"),
    ("2 > 1", "true"), ("1 > empty", "false"), ("empty <= 1", "false"), ("not (empty < 1)", "true"), ("\"b\" > \"A\"", "true"), ("\"item 9\" < \"Item 10\"", "true"),
    ("\"a\" <= \"A\"", "true"),
    ("1 < \"2\"", "!not_comparable"), ("true > false", "!not_comparable"), ("[1] < [2]", "!not_comparable"), ("prop(\"Status\") > \"Done\"", "true"),
    ("prop(\"Due date\") > today()", "true"), ("today() == now()", "true"), ("today() >= now()", "true"), ("now() > prop(\"Created\")", "true"),
    ("prop(\"Trip\") == today()", "false"),
    ("prop(\"Trip\") <= today()", "true"), ("prop(\"Trip\") > now()", "true"), ("dateStart(prop(\"Trip\")) == today()", "true"),
  ])
  func shouldCompare(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("if(true, 1, 2)", "1"), ("if(false, 1, 2)", "2"), ("if(false, 1)", ""), ("if(empty, 1, 2)", "2"), ("if(1, 1, 2)", "!expects_flag"), ("if(\"yes\", 1, 2)", "!expects_flag"),
    ("if(true, 1, 1 / 0)", "1"), ("if(prop(\"Done\"), \"x\", \"y\")", "x"), ("prop(\"Done\").if(1, 2)", "1"), ("ifs(false, 1, true, 2, 3)", "2"),
    ("ifs(false, 1, false, 2, 3)", "3"),
    ("ifs(false, 1, false, 2)", ""), ("ifs(true, 1, 1 / 0 > 1, 2)", "1"), ("ifError(1 / 0, \"none\")", "none"), ("ifError(5, 1 / 0)", "5"),
    ("ifError(1 / 0, 1 / 0)", "!division_by_zero"),
    ("ifError(prop(\"Broken\"), 0)", "0"), ("prop(\"Broken\") + 1", "!broken_rollup"), ("ifError([1, 2].map(let(x, 1, x / 0)), 7) + let(y, 2, y)", "9"),
    ("empty(empty)", "true"), ("empty(\"\")", "true"), ("empty([])", "true"), ("empty(0)", "false"), ("empty(false)", "false"), ("empty(prop(\"Nothing\"))", "true"),
    ("prop(\"Note\").empty()", "false"),
    ("let(x, 2, x * x)", "4"), ("let(x, 2, let(x, x + 1, x)) + let(x, 5, x)", "8"), ("lets(a, 1, b, a + 1, c, b * 10, [a, b, c])", "1, 2, 20"), ("lets(a, 1, a)", "1"),
    ("let(\u{E9}t\u{E9}, 3, \u{E9}t\u{E9} + 1)", "4"), ("let(sum, 3, sum(sum, 1))", "4"), ("LET(x, 1, IF(x == 1, Lower(\"A\"), 2))", "a"),
  ])
  func shouldDecide(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("length(\"\u{1F469}\u{200D}\u{1F467}e\u{301}\")", "2"), ("length(\"\")", "0"), ("length(empty)", "0"), ("length([1, empty])", "2"), ("length(prop(\"Colors\"))", "2"),
    ("length(12)", "!expects_text"),
    ("contains(\"abc\", \"bc\")", "true"), ("contains(\"abc\", \"BC\")", "false"), ("contains(\"abc\", \"\")", "true"), ("contains(empty, \"a\")", "false"),
    ("contains(\"aab\", \"ab\")", "true"),
    ("contains(prop(\"Colors\"), \"lue\")", "true"), ("contains(12, 1)", "!expects_text"), ("contains([1], \"1\")", "!expects_text"),
    ("contains(\"cafe\u{301}\", \"\u{E9}\")", "true"),
    ("startsWith(\"abc\", \"ab\")", "true"), ("startsWith(\"abc\", \"b\")", "false"), ("startsWith(\"a\", \"abc\")", "false"), ("endsWith(\"abc\", \"bc\")", "true"),
    ("endsWith(\"abc\", \"ab\")", "false"),
    ("endsWith(\"bc\", \"abc\")", "false"), ("lower(\"\u{C4}B\")", "\u{E4}b"), ("upper(\"stra\u{DF}e\")", "STRASSE"), ("upper(empty)", ""), ("lower(1)", "!expects_text"),
    ("trim(\" \\n a b \\t\")", "a b"),
    ("replace(\"aaa\", \"a\", \"b\")", "baa"), ("replaceAll(\"aaa\", \"a\", \"b\")", "bbb"), ("replaceAll(\"aaa\", \"aa\", \"b\")", "ba"),
    ("replaceAll(\"abc\", \"\", \"x\")", "abc"),
    ("replaceAll(\"abc\", \"b\", empty)", "ac"), ("replaceAll(\"a*b\", \"*\", \"-\")", "a-b"), ("replace(\"abc\", \"x\", \"y\")", "abc"),
    ("replace(\"a1\", 1, 2)", "!expects_text"),
    ("split(\"a,b,,c\", \",\").length()", "4"), ("split(\"\", \",\").length()", "0"), ("split(\"abc\", \"\")", "a, b, c"), ("split(\"abc\", \"x\")", "abc"),
    ("split(\",\", \",\").length()", "2"),
    ("join([1, \"b\", true, empty, today()], \" \")", "1 b true 2026-03-09"), ("join([\"a\", \"b\"])", "a, b"), ("join([], \"-\")", ""),
    ("prop(\"Colors\").join(\"/\")", "Red/Blue"), ("join(\"a\", \"b\")", "!expects_list"),
    ("substring(\"abcdef\", 1, 3)", "bc"), ("substring(\"abcdef\", 2)", "cdef"), ("substring(\"abcdef\", -2)", "ef"), ("substring(\"abcdef\", 1, -1)", "bcde"),
    ("substring(\"abc\", 5)", ""),
    ("substring(\"abc\", 2, 1)", ""), ("substring(\"abc\", -9, 99)", "abc"), ("substring(\"abc\", 0.5)", "!expects_whole_number"),
    ("substring(\"\u{1F469}\u{200D}\u{1F467}b\", 0, 1)", "\u{1F469}\u{200D}\u{1F467}"),
    ("repeat(\"ab\", 2)", "abab"), ("repeat(\"ab\", 0)", ""), ("repeat(\"ab\", -1)", "!argument_out_of_range"), ("repeat(\"ab\", 1e9)", "!too_large"), ("repeat(\"\", 1e9)", ""),
    ("repeat(\"a\", empty)", ""),
    ("format(0.5)", "0.5"), ("format(1e20)", "100000000000000000000"), ("format(true)", "true"), ("format(empty)", ""), ("format(prop(\"Due date\"))", "2026-03-12"),
    ("format([1, 2])", "1, 2"),
    ("name(prop(\"Project\"))", "Website"), ("prop(\"Related\").map(name(current).upper())", "WEBSITE, BOOK"), ("name(prop(\"Status\"))", "In progress"),
    ("name(\"a\")", "!expects_page"), ("name(empty)", ""),
    ("id(prop(\"Project\"))", "0190f3a0-0000-7000-8000-000000000110"), ("id(prop(\"Status\"))", "!expects_page"),
  ])
  func shouldHandleText(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("test(\"abc\", \"a*\")", "true"), ("test(\"abc\", \"b\")", "false"), ("test(\"abc\", \"*b*\")", "true"), ("test(\"abc\", \"a?c\")", "true"),
    ("test(\"ac\", \"a?c\")", "false"), ("test(\"\", \"*\")", "true"),
    ("test(\"\", \"\")", "true"), ("test(\"a\", \"\")", "false"), ("test(\"a*c\", \"a\\\\*c\")", "true"), ("test(\"abc\", \"a\\\\*c\")", "false"),
    ("test(\"abab\", \"*ab\")", "true"),
    ("test(\"abc\", \"***\")", "true"), ("test(\"a\\\\\", \"a\\\\\")", "true"), ("match(\"a-b-c\", \"*-*\")", "a, b-c"), ("match(\"a-b-c\", \"*-?\")", "a-b, c"),
    ("match(\"abc\", \"x*\").empty()", "true"),
    ("match(\"abc\", \"abc\").empty()", "true"), ("match(\"abc\", \"?*?\")", "a, b, c"), ("match(\"ab\", \"*b*\").length()", "2"),
  ])
  func shouldMatchWildcards(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("toNumber(\" 12.50 \")", "12.5"), ("toNumber(\"-3e2\")", "-300"), ("toNumber(\"1,5\")", "!not_a_number"), ("toNumber(\"12 kg\")", "!not_a_number"), ("toNumber(\"\")", ""),
    ("toNumber(true)", "1"),
    ("toNumber(false)", "0"), ("toNumber(today())", "!expects_text"), ("toNumber(\"1e90\")", "!number_too_large"), ("round(2.5)", "3"), ("round(-2.5)", "-3"),
    ("round(2.345, 2)", "2.35"),
    ("round(1250, -2)", "1300"), ("round(1.5, 0.5)", "!expects_whole_number"), ("round(1, 99)", "!argument_out_of_range"), ("round(1.55, empty)", "2"), ("round(empty, 2)", ""),
    ("round(\"1\")", "!expects_number"),
    ("floor(-1.5)", "-2"), ("floor(1.5)", "1"), ("floor(2)", "2"), ("ceil(-1.5)", "-1"), ("ceil(1.2)", "2"), ("abs(-2.5)", "2.5"), ("abs(empty)", ""), ("sign(0)", "0"),
    ("sign(-0.1)", "-1"), ("sign(9)", "1"),
    ("sqrt(2)", "1.414213562373095"), ("sqrt(0)", "0"), ("sqrt(2.25)", "1.5"), ("sqrt(1e30) == 1e15", "true"), ("sqrt(1e-20) == 1e-10", "true"), ("sqrt(-1)", "!no_real_result"),
    ("round(sqrt(2) ^ 2, 15)", "2"), ("pow(2, 10)", "1024"), ("pow(2, empty)", ""), ("pow(2, \"a\")", "!expects_number"), ("mod(-7, 3)", "2"),
    ("mod(empty, \"a\")", "!expects_number"),
    ("min(3, 1, 2)", "1"), ("max([3, 1], 2, empty)", "3"), ("min()", "!wrong_argument_count"), ("min(empty)", ""), ("max([])", ""), ("max(1, \"2\")", "!expects_number"),
    ("min(1, today())", "!not_comparable"),
    ("max(today(), prop(\"Trip\"))", "2026-03-11 18:30"), ("min([today(), prop(\"Created\")])", "2026-03-01 08:00"), ("sum(prop(\"Prices\"))", "6"), ("sum(1, [2, [3]])", "6"),
    ("sum([])", ""),
    ("empty(sum(empty))", "true"), ("sum(\"1\")", "!expects_number"), ("sum(today())", "!expects_number"), ("mean(prop(\"Prices\"))", "2"), ("mean([])", ""),
    ("median(4, 1, 3, 2)", "2.5"), ("median(5)", "5"),
    ("sum(prop(\"Mixed\"))", "!loop"), ("mean(1, 1, 2) * 3", "4"),
  ])
  func shouldMeasureNumbers(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test(arguments: [
    ("first([1, 2])", "1"), ("first([])", ""), ("last([1, 2])", "2"), ("first(prop(\"Colors\"))", "Red"), ("last(\"abc\")", "!expects_list"), ("at([1, 2, 3], 0)", "1"),
    ("at([1, 2, 3], -1)", "3"),
    ("at([1, 2, 3], 3)", ""), ("at([1, 2, 3], -4)", ""), ("at([1], 0.5)", "!expects_whole_number"), ("at([1], empty)", ""), ("slice([1, 2, 3, 4], 1)", "2, 3, 4"),
    ("slice([1, 2, 3, 4], -2)", "3, 4"),
    ("slice([1, 2, 3, 4], 1, -1)", "2, 3"), ("slice([1, 2], 5)", ""), ("sort([3, 1, empty, 2])", "1, 2, 3"), ("sort([3, 1, empty, 2]).last().empty()", "true"),
    ("sort([\"b\", \"A\", \"c10\", \"c9\"])", "A, b, c9, c10"),
    ("sort([1, \"a\"])", "!not_comparable"), ("sort([true, 1])", "!not_comparable"), ("sort([true, false])", "false, true"), ("sort([[1]])", "!not_comparable"),
    ("sort([\"ccc\", \"a\", \"bb\", \"d\"], length(current))", "a, d, bb, ccc"),
    ("sort([1, 2, 3], -current)", "3, 2, 1"), ("sort([prop(\"Due date\"), today()]).first()", "2026-03-09"), ("prop(\"Related\").sort()", "Book, Website"),
    ("reverse([1, 2])", "2, 1"),
    ("unique([1, 1.0, \"a\", \"a\", \"A\", empty, \"\"]).length()", "4"), ("unique(concat(prop(\"Colors\"), [\"Red\"]))", "Red, Blue"), ("count([1, empty, 3])", "2"),
    ("count([1, 2, 3], current > 1)", "2"),
    ("count(prop(\"Colors\"))", "2"), ("filter([1, 2, 3], current != 2)", "1, 3"), ("filter([1, 2, 3], index > 0)", "2, 3"), ("filter([1], current)", "!expects_flag"),
    ("filter(prop(\"Colors\"), current == \"Red\")", "Red"),
    ("map([1, 2], current + index)", "1, 3"), ("map([[1, 2], [3]], current.map(current * 2).sum())", "6, 6"),
    ("map([1, 2], let(x, current, [10, 20].map(current * x).sum()))", "30, 60"),
    ("some([], true)", "false"), ("some([1, 2], current == 2)", "true"), ("every([], false)", "true"), ("every([1, 2], current > 0)", "true"),
    ("every([1, 2], current > 1)", "false"),
    ("find([1, 2, 3], current > 1)", "2"), ("find([1], current > 1)", ""), ("prop(\"Related\").find(current == \"Book\")", "Book"),
    ("flat([1, [2, [3]], prop(\"Colors\")]).length()", "5"),
    ("includes([1, 2], 2)", "true"), ("includes([1, 2], \"2\")", "false"), ("includes(prop(\"Colors\"), \"Red\")", "true"), ("includes(prop(\"Colors\"), \"Re\")", "false"),
    ("includes([1, empty], empty)", "true"),
    ("concat([1], [2], prop(\"Colors\"))", "1, 2, Red, Blue"), ("concat([1], 2)", "!expects_list"), ("[prop(\"Status\"), prop(\"Price\")]", "In progress, 12.5"),
    ("prop(\"Prices\").length()", "4"),
  ])
  func shouldHandleLists(_ formula: String, _ expected: String) { check(formula, expected) }

  @Test func shouldGiveEveryExampleInTheCatalogItsResult() throws {
    for entry in FormulaCatalog.entries {
      guard let result = entry.result else {
        #expect(throws: Never.self) { try Formula.parse(entry.example) }
        continue
      }
      check(entry.example, result)
    }
    #expect(Set(FormulaCatalog.entries.map(\.id)).count == FormulaCatalog.entries.count)
    #expect(Set(FormulaCatalog.entries.compactMap(\.function)) == Set(FormulaFunction.allCases))
  }

  @Test func shouldKeepPagesAndTagsAndTurnOptionsIntoTheirNames() {
    #expect(sample.value("prop(\"Project\")") == .pages([FormulaSample.site]))
    #expect(sample.value("prop(\"Related\").filter(current == \"Book\")") == .list([.pages([FormulaSample.book])]))
    #expect(sample.value("prop(\"Tags\")") == .tags([FormulaSample.tag]))
    #expect(sample.value("prop(\"Status\")") == .text("In progress"))
    #expect(sample.value("prop(\"Colors\")") == .text("Red, Blue"))
    #expect(sample.value("[prop(\"Status\"), \"\"]") == .list([.text("In progress"), .empty]))
    for formula in ["\"\"", "[]", "trim(\" \")", "", "  /* nothing */ "] { #expect(sample.value(formula) == .empty, "\(formula)") }
  }
}
