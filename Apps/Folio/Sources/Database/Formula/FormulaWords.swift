import FolioCore
import Foundation

/// The formula language in words: what is wrong, and what each part of it does. Names, usages and examples are code and stay as they are in every language.
nonisolated enum FormulaWords {
  /// What is wrong, without the place, for a cell.
  static func short(_ fault: FormulaFault) -> LocalizedStringResource {
    switch fault {
    case .tooLong: LocalizedStringResource("The formula is too long", table: "Database")
    case .tooDeep: LocalizedStringResource("Too many brackets and functions inside one another", table: "Database")
    case .unexpectedCharacter: LocalizedStringResource("A character here means nothing in a formula", table: "Database")
    case .unexpectedToken: LocalizedStringResource("Something here doesn’t belong", table: "Database")
    case .unexpectedEnd: LocalizedStringResource("Something is missing at the end", table: "Database")
    case .openText: LocalizedStringResource("The closing quote is missing", table: "Database")
    case .openComment: LocalizedStringResource("The comment isn’t closed", table: "Database")
    case .unknownEscape: LocalizedStringResource("A backslash is followed by something it can’t change", table: "Database")
    case .invalidNumber: LocalizedStringResource("The number is too large or too long", table: "Database")
    case .chainedComparison: LocalizedStringResource("Compare two values at a time", table: "Database")
    case .expectsName: LocalizedStringResource("A new name is needed here", table: "Database")
    case .expectsPropertyName: LocalizedStringResource("The name of a property is needed, in quotes", table: "Database")
    case .unknownFunction: LocalizedStringResource("There is no such function", table: "Database")
    case .wrongArgumentCount: LocalizedStringResource("The function got too few or too many values", table: "Database")
    case .unknownName: LocalizedStringResource("Nothing has this name", table: "Database")
    case .unknownProperty: LocalizedStringResource("There is no such property", table: "Database")
    case .ambiguousProperty: LocalizedStringResource("Several properties have this name", table: "Database")
    case .loop: LocalizedStringResource("This value depends on itself", table: "Database")
    case .absentProperty: LocalizedStringResource("The formula names a deleted property", table: "Database")
    case .expectsNumber: LocalizedStringResource("A number is needed here", table: "Database")
    case .expectsWholeNumber: LocalizedStringResource("A whole number is needed here", table: "Database")
    case .expectsText: LocalizedStringResource("Text is needed here", table: "Database")
    case .expectsFlag: LocalizedStringResource("A yes or no is needed here", table: "Database")
    case .expectsDate: LocalizedStringResource("A date is needed here", table: "Database")
    case .expectsList: LocalizedStringResource("A list is needed here", table: "Database")
    case .expectsPage: LocalizedStringResource("A page is needed here", table: "Database")
    case .notComparable: LocalizedStringResource("These kinds of values can’t be compared or mixed", table: "Database")
    case .notANumber: LocalizedStringResource("The text isn’t a number", table: "Database")
    case .notADate: LocalizedStringResource("The text isn’t a date", table: "Database")
    case .unknownUnit: LocalizedStringResource("This isn’t a unit of time", table: "Database")
    case .argumentOutOfRange: LocalizedStringResource("A number is too large or too small for this function", table: "Database")
    case .divisionByZero: LocalizedStringResource("Division by zero", table: "Database")
    case .numberTooLarge: LocalizedStringResource("The number is too large", table: "Database")
    case .noRealResult: LocalizedStringResource("A negative number has no such root", table: "Database")
    case .dateOutOfRange: LocalizedStringResource("The date is outside the years 1 to 9999", table: "Database")
    case .rangeReversed: LocalizedStringResource("The end is before the start", table: "Database")
    case .tooLarge: LocalizedStringResource("The result is too large", table: "Database")
    case .tooManySteps: LocalizedStringResource("The formula does too much for one row", table: "Database")
    }
  }

  /// What is wrong at a place, for the editor.
  static func message(for issue: FormulaIssue) -> LocalizedStringResource {
    switch issue.fault {
    case .unexpectedCharacter: LocalizedStringResource("“\(issue.token)” means nothing in a formula", table: "Database")
    case .unexpectedToken: LocalizedStringResource("“\(issue.token)” doesn’t belong here", table: "Database")
    case .unknownFunction: LocalizedStringResource("There is no function “\(issue.token)”", table: "Database")
    case .unknownName: LocalizedStringResource("Nothing is called “\(issue.token)”. Text needs quotes.", table: "Database")
    case .unknownProperty: LocalizedStringResource("There is no property \(issue.token)", table: "Database")
    case .ambiguousProperty: LocalizedStringResource("Several properties are called \(issue.token). Choose one from the list.", table: "Database")
    case .openComment: LocalizedStringResource("The comment isn’t closed with */", table: "Database")
    case .unknownEscape: LocalizedStringResource("After a backslash only n, t, a quote or another backslash works", table: "Database")
    case .chainedComparison: LocalizedStringResource("Compare two values at a time: a < b and b < c", table: "Database")
    case .expectsName: LocalizedStringResource("“let” needs a new name first", table: "Database")
    case .expectsNumber: LocalizedStringResource("A number is needed here. For text use toNumber.", table: "Database")
    case .expectsText: LocalizedStringResource("Text is needed here. Turn a value into text with format.", table: "Database")
    case .expectsFlag: LocalizedStringResource("A yes or no is needed here, such as a comparison", table: "Database")
    case .expectsDate: LocalizedStringResource("A date is needed here. For text use parseDate.", table: "Database")
    case .notADate: LocalizedStringResource("The text isn’t a date such as 2026-03-09", table: "Database")
    case .unknownUnit: LocalizedStringResource("Use years, quarters, months, weeks, days, hours or minutes", table: "Database")
    default: short(issue.fault)
    }
  }

  static func name(of category: FormulaCategory) -> LocalizedStringResource {
    switch category {
    case .values: LocalizedStringResource("Values", table: "Database")
    case .operators: LocalizedStringResource("Operators", table: "Database")
    case .logic: LocalizedStringResource("Logic", table: "Database")
    case .text: LocalizedStringResource("Text", table: "Database")
    case .numbers: LocalizedStringResource("Numbers", table: "Database")
    case .dates: LocalizedStringResource("Dates", table: "Database")
    case .lists: LocalizedStringResource("Lists", table: "Database")
    case .pages: LocalizedStringResource("Pages", table: "Database")
    }
  }

  static func name(of type: FormulaType) -> LocalizedStringResource {
    switch type {
    case .number: LocalizedStringResource("Number", table: "Database")
    case .text: LocalizedStringResource("Text", table: "Database")
    case .date: LocalizedStringResource("Date", table: "Database")
    case .flag: LocalizedStringResource("Yes or No", table: "Database")
    case .list: LocalizedStringResource("List", table: "Database")
    case .unknown: LocalizedStringResource("Depends on the Row", table: "Database")
    }
  }

  static func description(of entry: FormulaCatalogEntry) -> LocalizedStringResource {
    if let function = entry.function { return description(of: function) }
    if let item = FormulaOperator.allCases.first(where: { "operator.\($0.rawValue)" == entry.id }) { return description(of: item) }
    return switch entry.id {
    case "value.number": LocalizedStringResource("A number, always with a point before the decimals.", table: "Database")
    case "value.text": LocalizedStringResource("A text, in straight or curly quotes.", table: "Database")
    case "value.true": LocalizedStringResource("Yes, like a checked box.", table: "Database")
    case "value.false": LocalizedStringResource("No, like an unchecked box.", table: "Database")
    case "value.empty": LocalizedStringResource("Nothing, like a cell without a value.", table: "Database")
    case "value.list": LocalizedStringResource("Several values in square brackets.", table: "Database")
    case "value.method": LocalizedStringResource("A function can also follow its first value, after a point.", table: "Database")
    case "value.current": LocalizedStringResource("The item a list function is working on.", table: "Database")
    case "value.index": LocalizedStringResource("The place of that item. The first is 0.", table: "Database")
    default: LocalizedStringResource("A note to yourself. It changes nothing.", table: "Database")
    }
  }

  private static func description(of item: FormulaOperator) -> LocalizedStringResource {
    switch item {
    case .choice: LocalizedStringResource("Chooses between two values: the first when the condition is met, else the second.", table: "Database")
    case .or: LocalizedStringResource("Yes when at least one side is yes.", table: "Database")
    case .and: LocalizedStringResource("Yes only when both sides are yes.", table: "Database")
    case .not: LocalizedStringResource("Turns yes into no and no into yes.", table: "Database")
    case .equal: LocalizedStringResource("Whether two values are the same.", table: "Database")
    case .notEqual: LocalizedStringResource("Whether two values differ.", table: "Database")
    case .greater: LocalizedStringResource("Whether the first value is more, or later.", table: "Database")
    case .greaterOrEqual: LocalizedStringResource("Whether the first value is more or the same.", table: "Database")
    case .less: LocalizedStringResource("Whether the first value is less, or earlier.", table: "Database")
    case .lessOrEqual: LocalizedStringResource("Whether the first value is less or the same.", table: "Database")
    case .add: LocalizedStringResource("Adds two numbers. With a text on either side it puts both together as text.", table: "Database")
    case .subtract: LocalizedStringResource("Takes the second number from the first.", table: "Database")
    case .multiply: LocalizedStringResource("Multiplies two numbers.", table: "Database")
    case .divide: LocalizedStringResource("Divides the first number by the second.", table: "Database")
    case .remainder: LocalizedStringResource("What is left over after dividing.", table: "Database")
    case .negative: LocalizedStringResource("Makes a number negative.", table: "Database")
    case .power: LocalizedStringResource("Raises a number to a power.", table: "Database")
    }
  }

  private static func description(of function: FormulaFunction) -> LocalizedStringResource {
    switch function {
    case .prop: LocalizedStringResource("The value of a property, by its name in quotes. A name alone works too when it has only letters, digits and spaces.", table: "Database")
    case .let: LocalizedStringResource("Gives a value a name and uses it in what follows, so that it is written only once.", table: "Database")
    case .lets: LocalizedStringResource("Names several values, one after the other. Each can use the ones before it.", table: "Database")
    case .if: LocalizedStringResource("Gives the first value when the condition is met, the other one when it isn’t.", table: "Database")
    case .ifs: LocalizedStringResource("Gives the value after the first condition that is met. A last value alone is for all other cases.", table: "Database")
    case .ifError: LocalizedStringResource("Gives another value when the first can’t be worked out.", table: "Database")
    case .empty: LocalizedStringResource("Whether there is nothing in a value. Zero and unchecked count as something.", table: "Database")
    case .format: LocalizedStringResource("Turns any value into text.", table: "Database")
    case .length: LocalizedStringResource("Counts the characters of a text or the items of a list.", table: "Database")
    case .contains: LocalizedStringResource("Whether a text has another text in it. Capital letters matter.", table: "Database")
    case .startsWith: LocalizedStringResource("Whether a text begins with another text.", table: "Database")
    case .endsWith: LocalizedStringResource("Whether a text ends with another text.", table: "Database")
    case .lower: LocalizedStringResource("Writes a text in small letters.", table: "Database")
    case .upper: LocalizedStringResource("Writes a text in capital letters.", table: "Database")
    case .trim: LocalizedStringResource("Takes spaces and line breaks off both ends of a text.", table: "Database")
    case .replace: LocalizedStringResource("Puts another text in the first place where a part is found.", table: "Database")
    case .replaceAll: LocalizedStringResource("Puts another text in every place where a part is found.", table: "Database")
    case .split: LocalizedStringResource("Cuts a text into a list at each separator.", table: "Database")
    case .join: LocalizedStringResource("Puts the items of a list together as one text, with a comma or your own separator between them.", table: "Database")
    case .substring: LocalizedStringResource("Takes a part of a text. Counting starts at 0, and the end isn’t included.", table: "Database")
    case .repeat: LocalizedStringResource("Writes a text several times in a row.", table: "Database")
    case .test: LocalizedStringResource("Whether the whole text fits a pattern. In it, * stands for any characters and ? for one.", table: "Database")
    case .match: LocalizedStringResource("Lists what the * and ? of a pattern stand for in a text.", table: "Database")
    case .toNumber: LocalizedStringResource("Reads a number from a text. A checked box gives 1, an unchecked one 0.", table: "Database")
    case .round: LocalizedStringResource("Rounds a number, to whole numbers or to the places you give.", table: "Database")
    case .floor: LocalizedStringResource("Rounds a number down.", table: "Database")
    case .ceil: LocalizedStringResource("Rounds a number up.", table: "Database")
    case .abs: LocalizedStringResource("Takes the minus sign off a number.", table: "Database")
    case .sign: LocalizedStringResource("Gives 1 for a number above zero, -1 for one below and 0 for zero.", table: "Database")
    case .min: LocalizedStringResource("The smallest of some numbers, or the earliest of some dates.", table: "Database")
    case .max: LocalizedStringResource("The largest of some numbers, or the latest of some dates.", table: "Database")
    case .sum: LocalizedStringResource("Adds numbers and lists of numbers up.", table: "Database")
    case .mean: LocalizedStringResource("The average of some numbers.", table: "Database")
    case .median: LocalizedStringResource("The number in the middle when they are put in order.", table: "Database")
    case .sqrt: LocalizedStringResource("The square root of a number.", table: "Database")
    case .pow: LocalizedStringResource("A number multiplied by itself the given number of times.", table: "Database")
    case .mod: LocalizedStringResource("What is left over after a division.", table: "Database")
    case .now: LocalizedStringResource("The day and the time it is.", table: "Database")
    case .today: LocalizedStringResource("The day it is.", table: "Database")
    case .dateAdd: LocalizedStringResource("Moves a date later by a number of years, quarters, months, weeks, days, hours or minutes.", table: "Database")
    case .dateSubtract: LocalizedStringResource("Moves a date earlier by a number of units.", table: "Database")
    case .dateBetween: LocalizedStringResource("Counts the whole units from the second date to the first.", table: "Database")
    case .dateStart: LocalizedStringResource("The first day of a date range.", table: "Database")
    case .dateEnd: LocalizedStringResource("The last day of a date range.", table: "Database")
    case .dateRange: LocalizedStringResource("Makes a range of two dates.", table: "Database")
    case .year: LocalizedStringResource("The year of a date.", table: "Database")
    case .month: LocalizedStringResource("The month of a date, from 1 to 12.", table: "Database")
    case .day: LocalizedStringResource("The day of the month.", table: "Database")
    case .weekday: LocalizedStringResource("The day of the week, from 1 for Monday to 7 for Sunday.", table: "Database")
    case .week: LocalizedStringResource("The number of the week in its year.", table: "Database")
    case .hour: LocalizedStringResource("The hour of a date that has a time.", table: "Database")
    case .minute: LocalizedStringResource("The minute of a date that has a time.", table: "Database")
    case .formatDate: LocalizedStringResource("Writes a date the way a pattern says, such as YYYY for the year, MMMM for the month and D for the day.", table: "Database")
    case .parseDate: LocalizedStringResource("Reads a date from a text that starts with the year.", table: "Database")
    case .first: LocalizedStringResource("The first item of a list.", table: "Database")
    case .last: LocalizedStringResource("The last item of a list.", table: "Database")
    case .at: LocalizedStringResource("The item at a place of a list. Counting starts at 0, and -1 is the last one.", table: "Database")
    case .slice: LocalizedStringResource("Some of the items of a list, from one place up to another.", table: "Database")
    case .sort: LocalizedStringResource("Puts a list in order, by its items or by what you work out for each.", table: "Database")
    case .reverse: LocalizedStringResource("Turns the order of a list around.", table: "Database")
    case .unique: LocalizedStringResource("Leaves out items that are there twice.", table: "Database")
    case .count: LocalizedStringResource("Counts the items that aren’t empty, or those that meet a condition.", table: "Database")
    case .filter: LocalizedStringResource("Keeps the items that meet a condition.", table: "Database")
    case .map: LocalizedStringResource("Works something out for each item and lists the results.", table: "Database")
    case .some: LocalizedStringResource("Whether at least one item meets a condition.", table: "Database")
    case .every: LocalizedStringResource("Whether all items meet a condition.", table: "Database")
    case .find: LocalizedStringResource("The first item that meets a condition.", table: "Database")
    case .flat: LocalizedStringResource("Opens the lists inside a list.", table: "Database")
    case .includes: LocalizedStringResource("Whether a value is one of the items of a list.", table: "Database")
    case .concat: LocalizedStringResource("Joins several lists into one.", table: "Database")
    case .name: LocalizedStringResource("The title of a page, or the name of an option, a tag or a file.", table: "Database")
    case .id: LocalizedStringResource("The identifier of a page.", table: "Database")
    }
  }
}
