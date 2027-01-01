import SwiftUI

// Filters for long lists. Part of AppParts: change it there, never inside an app.
//
// Two halves that work together: chips to press for what's wanted most of the time, and rules for everything else, as in Plex: a field, how it's
// compared, and with what. Rules are chained with "and" or "or", and groups of rules go inside each other, as in the Finder's search. A filter can be kept under a name. An app only says what its things are made of, once:
//
//     let kit = PartFilterKit<Song>(groups: [
//         .init("genre", "Genre", order: .name, limit: 40) { $0.genres },
//         .init("decade", "Decade", name: { $0 + "s" }) { [$0.year.map { String($0 / 10 * 10) }].compactMap { $0 } },
//     ], fields: [
//         .text("artist", "Artist", section: "Music") { [$0.artist] },
//         .number("length", "Length", section: "Music", unit: "min.", usual: 4, starts: .atMost) { $0.seconds / 60 },
//         .date("added", "Added", section: "You") { $0.addedAt },
//     ])
//
// and puts three things on the page: `PartFilterButton` beside the sorting, `PartFilterChips` above the list, `PartFilterEmpty` where nothing is left.
// The list itself is `kit.apply(filter, songs)`. Keep a filter with `@AppStorage`: it's written down as JSON.
// What a group or a rule asks is answered from the list alone, so it's instant and needs no connection.

// MARK: - What's chosen

/// The chips that are on and the rules. It knows nothing of the app: what an id means says the `PartFilterKit`.
struct PartFilter: Hashable, RawRepresentable {
    /// By the id of their group. A group with nothing chosen isn't in it.
    private(set) var picks: [String: Set<String>] = [:]
    var rules: [PartFilterRule] = []
    /// One of the rules is enough.
    var anyRule = false

    init() {}
    subscript(_ group: String) -> Set<String> {
        get { picks[group] ?? [] }
        set { picks[group] = newValue.isEmpty ? nil : newValue }
    }
    mutating func toggle(_ value: String, in group: String, only: Bool = false) {
        if only { self[group] = self[group] == [value] ? [] : [value] } else { self[group].formSymmetricDifference([value]) }
    }

    // Written down as {"genre":["Jazz"],"rules":[…],"anyRule":true}. Everything may be missing, and what a newer version wrote is left out, not the rest with it.

    /// How a group is written down. Only for an app that wrote its filters before this part existed: set it before the first one is read.
    enum Written: Sendable { case list, one, numbers, yes }
    nonisolated(unsafe) static var written: [String: Written] = [:]

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ text: String) { stringValue = text }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
    private struct Stored: Codable {
        var filter = PartFilter()
        init(_ filter: PartFilter) { self.filter = filter }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            for key in c.allKeys where key.stringValue != "rules" && key.stringValue != "anyRule" {
                let id = key.stringValue
                if let many = try? c.decode([String].self, forKey: key) { filter[id] = Set(many) }
                // "all" is nothing chosen, as some wrote it.
                else if let one = try? c.decode(String.self, forKey: key) { if one != "all" { filter[id] = [one] } }
                else if let numbers = try? c.decode([Int].self, forKey: key) { filter[id] = Set(numbers.map(String.init)) }
                else if (try? c.decode(Bool.self, forKey: key)) == true { filter[id] = [id] }
            }
            filter.rules = ((try? c.decode([Maybe].self, forKey: Key("rules"))) ?? []).compactMap(\.rule)
            filter.anyRule = (try? c.decode(Bool.self, forKey: Key("anyRule"))) ?? false
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            for (id, values) in filter.picks {
                switch PartFilter.written[id] ?? .list {
                case .list: try c.encode(values.sorted(), forKey: Key(id))
                case .one: try c.encode(values.sorted()[0], forKey: Key(id))
                case .numbers: try c.encode(values.compactMap { Int($0) }.sorted(), forKey: Key(id))
                case .yes: try c.encode(true, forKey: Key(id))
                }
            }
            let ready = PartFilterRule.ready(filter.rules)
            if !ready.isEmpty { try c.encode(ready, forKey: Key("rules")) }
            if filter.anyRule, ready.count > 1 { try c.encode(true, forKey: Key("anyRule")) }
        }
    }
    /// A rule of a newer version is skipped.
    fileprivate struct Maybe: Decodable { let rule: PartFilterRule?; init(from decoder: Decoder) throws { rule = try? PartFilterRule(from: decoder) } }

    init?(rawValue: String) {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: Data(rawValue.utf8)) else { return nil }
        self = stored.filter
    }
    var rawValue: String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(Stored(self))).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    // Not by the JSON, as the standard one for raw values would.
    static func == (a: PartFilter, b: PartFilter) -> Bool { a.picks == b.picks && a.rules == b.rules && a.anyRule == b.anyRule }
    func hash(into hasher: inout Hasher) { hasher.combine(picks); hasher.combine(rules); hasher.combine(anyRule) }
    /// Shows the same: rules with nothing filled in yet don't count.
    func isLike(_ other: PartFilter) -> Bool { ready == other.ready }
    private var ready: PartFilter {
        var f = self
        f.rules = PartFilterRule.ready(f.rules)
        if f.rules.count < 2 { f.anyRule = false }
        return f
    }
}

/// "Duration · at most · 100 min.", or a group of such rules.
struct PartFilterRule: Codable, Hashable, Identifiable, Sendable {
    enum Shape: Sendable { case text, choice, number, date, flag, group
        var tests: [Test] {
            switch self {
            case .text: [.contains, .lacks]
            case .choice: [.any, .none]
            case .number: [.atLeast, .atMost, .exactly]
            case .date: [.within, .before]
            case .flag: [.yes, .no]
            case .group: [.allOf, .anyOf, .noneOf]
            }
        }
    }
    enum Test: String, Codable, Sendable {
        case any, none, contains, lacks, exactly, atLeast, atMost, within, before, yes, no, allOf, anyOf, noneOf

        var shape: Shape {
            switch self {
            case .contains, .lacks: .text
            case .any, .none: .choice
            case .exactly, .atLeast, .atMost: .number
            case .within, .before: .date
            case .yes, .no: .flag
            case .allOf, .anyOf, .noneOf: .group
            }
        }
        var title: String {
            switch self {
            case .any: partSay("is", "ist")
            case .none: partSay("is not", "ist nicht")
            case .contains: partSay("contains", "enthält")
            case .lacks: partSay("doesn’t contain", "enthält nicht")
            case .exactly: partSay("is exactly", "ist genau")
            case .atLeast: partSay("is at least", "ist mindestens")
            case .atMost: partSay("is at most", "ist höchstens")
            case .within: partSay("in the last", "in den letzten")
            case .before: partSay("not in the last", "nicht in den letzten")
            case .yes: partSay("Yes", "Ja")
            case .no: partSay("No", "Nein")
            case .allOf: partSay("All of these fit", "Alle davon passen")
            case .anyOf: partSay("One of these fits", "Eine davon passt")
            case .noneOf: partSay("None of these fits", "Keine davon passt")
            }
        }
    }
    enum Span: Int, Codable, CaseIterable, Sendable {
        case days = 1, weeks = 7, months = 30, years = 365
        func title(_ n: Int) -> String {
            switch self {
            case .days: n == 1 ? partSay("day", "Tag") : partSay("days", "Tagen")
            case .weeks: n == 1 ? partSay("week", "Woche") : partSay("weeks", "Wochen")
            case .months: n == 1 ? partSay("month", "Monat") : partSay("months", "Monaten")
            case .years: n == 1 ? partSay("year", "Jahr") : partSay("years", "Jahren")
            }
        }
    }

    /// Only while it's on screen. Two rules that say the same are equal.
    var id = UUID()
    let field: String
    var test: Test
    var text = ""
    var values: Set<String> = []
    var number = 0.0
    var span = Span.months
    /// Of a group: what's in it. Its field is empty.
    var rules: [PartFilterRule] = []
    var shape: Shape { test.shape }

    init(_ field: String, _ test: Test, text: String = "", values: Set<String> = [], number: Double = 0, span: Span = .months) {
        self.field = field; self.test = test; self.text = text; self.values = values; self.number = number; self.span = span
    }

    static func group(_ test: Test, _ rules: [PartFilterRule]) -> Self { var new = Self("", test); new.rules = rules; return new }

    private enum CodingKeys: String, CodingKey { case field = "f", test = "t", text = "x", values = "v", number = "n", span = "s", rules = "r" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        field = try c.decodeIfPresent(String.self, forKey: .field) ?? ""
        test = try c.decode(Test.self, forKey: .test)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        values = try c.decodeIfPresent(Set<String>.self, forKey: .values) ?? []
        number = try c.decodeIfPresent(Double.self, forKey: .number) ?? 0
        span = try c.decodeIfPresent(Span.self, forKey: .span) ?? .months
        rules = try c.decodeIfPresent([PartFilter.Maybe].self, forKey: .rules)?.compactMap(\.rule) ?? []
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if shape != .group { try c.encode(field, forKey: .field) }
        try c.encode(test, forKey: .test)
        switch shape {
        case .text: try c.encode(text, forKey: .text)
        case .choice: try c.encode(values.sorted(), forKey: .values)
        case .number: try c.encode(number, forKey: .number)
        case .date: try c.encode(number, forKey: .number); try c.encode(span, forKey: .span)
        case .flag: break
        case .group: try c.encode(rules, forKey: .rules)
        }
    }
    static func == (a: Self, b: Self) -> Bool { a.field == b.field && a.test == b.test && a.text == b.text && a.values == b.values && a.number == b.number && a.span == b.span && a.rules == b.rules }
    func hash(into hasher: inout Hasher) { hasher.combine(field); hasher.combine(test); hasher.combine(text); hasher.combine(values); hasher.combine(number); hasher.combine(span); hasher.combine(rules) }

    /// Nothing filled in yet: it lets everything through instead of nothing.
    var isReady: Bool {
        switch shape { case .text: !text.trimmingCharacters(in: .whitespaces).isEmpty; case .choice: !values.isEmpty; case .group: rules.contains(where: \.isReady); default: true }
    }
    /// Without what isn't filled in, in groups either.
    static func ready(_ rules: [PartFilterRule]) -> [PartFilterRule] {
        rules.filter(\.isReady).map { rule in var new = rule; new.rules = ready(rule.rules); return new }
    }
    /// The rule itself, or everything in a group and in the groups in it.
    var single: [PartFilterRule] { shape == .group ? rules.flatMap(\.single) : [self] }
    /// 7, 7.5
    static func plain(_ n: Double) -> String { n == n.rounded() ? String(Int(n)) : n.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }
}

// MARK: - What there is to choose

/// How something is read from an item. Asked once for a whole list, on the main thread, so it can gather there what isn't in the items themselves, such as
/// what's downloaded; what comes back is asked for every item, in the background too.
typealias PartFilterRead<Item, Value> = @MainActor @Sendable ([Item]) -> @Sendable (Item) -> Value

/// In which order choices stand.
enum PartFilterOrder: Sendable {
    /// What most of the list has first.
    case common
    case name
    /// This way, as far as the list has them. Others at the end.
    case these([String])
    case by(@Sendable (String, String) -> Bool)

    func sort(_ values: [String]) -> [String] {
        switch self {
        case .common: values
        case .name: values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        case .these(let order): values.enumerated().sorted { (order.firstIndex(of: $0.element) ?? .max, $0.offset) < (order.firstIndex(of: $1.element) ?? .max, $1.offset) }.map(\.element)
        case .by(let first): values.sorted(by: first)
        }
    }
}

/// Chips to press. An item has any number of values in it: its genres, its decade, "played".
struct PartFilterGroup<Item: Sendable>: Identifiable, Sendable {
    /// `segments`: one of few, side by side, with "All" in front. `one`: chips, one at a time. `many`: chips, one of those chosen is enough. `all`: every one chosen has to be there.
    enum Style: Sendable { case segments, one, many, all }
    let id: String, title: String, style: Style
    let order: PartFilterOrder
    /// So many of the commonest at most, and so many of them before "More".
    let limit: Int, shown: Int
    /// For the chip that stands in another group's line, such as HDR beside the resolutions.
    let beside: String?
    let name: @Sendable (String) -> String
    /// On the page, where the group's title isn't there to say what it's about.
    let chip: @Sendable (String) -> String
    let read: PartFilterRead<Item, [String]>

    /// `gather`: for what the items alone don't know, see `PartFilterRead`.
    init(_ id: String, _ title: String, _ style: Style = .many, order: PartFilterOrder = .common, limit: Int = 40, shown: Int = 14, beside: String? = nil,
         name: @escaping @Sendable (String) -> String = { $0 }, chip: (@Sendable (String) -> String)? = nil, gather: @escaping PartFilterRead<Item, [String]>) {
        self.id = id; self.title = title; self.style = style; self.order = order; self.limit = limit; self.shown = shown; self.beside = beside
        self.name = name; self.chip = chip ?? name; read = gather
    }
    init(_ id: String, _ title: String, _ style: Style = .many, order: PartFilterOrder = .common, limit: Int = 40, shown: Int = 14, beside: String? = nil,
         name: @escaping @Sendable (String) -> String = { $0 }, chip: (@Sendable (String) -> String)? = nil, read: @escaping @Sendable (Item) -> [String]) {
        self.init(id, title, style, order: order, limit: limit, shown: shown, beside: beside, name: name, chip: chip, gather: { _ in read })
    }
    func holds(_ values: [String], _ chosen: Set<String>) -> Bool { style == .all ? chosen.isSubset(of: values) : !chosen.isDisjoint(with: values) }
}

/// What a rule can ask for.
struct PartFilterField<Item: Sendable>: Identifiable, Sendable {
    enum Reading: Sendable {
        case text(PartFilterRead<Item, [String]>), choice(PartFilterRead<Item, [String]>), number(PartFilterRead<Item, Double?>), date(PartFilterRead<Item, Date?>), flag(PartFilterRead<Item, Bool>)
    }
    let id: String, title: String
    /// They stand together in the menu.
    let section: String
    let reading: Reading
    /// Behind the number.
    fileprivate(set) var unit = ""
    /// A number most people could mean, to begin with.
    fileprivate(set) var usual = 0.0
    fileprivate(set) var step = 1.0
    fileprivate(set) var range = 0.0...100_000
    fileprivate(set) var starts: PartFilterRule.Test
    /// In the empty field.
    fileprivate(set) var hint = ""
    /// Names from the list are offered while typing.
    fileprivate(set) var suggests = false
    fileprivate(set) var order = PartFilterOrder.name
    fileprivate(set) var name: @Sendable (String) -> String = { $0 }
    /// Something without a date was never played: that's not in the last months either.
    fileprivate(set) var isNeverOld = false
    /// Not offered in a list where this is so for nothing. Without it, a field is offered if anything has a value.
    fileprivate(set) var offered: (@Sendable (Item) -> Bool)?

    private init(_ id: String, _ title: String, _ section: String, _ reading: Reading, _ starts: PartFilterRule.Test) { self.id = id; self.title = title; self.section = section; self.reading = reading; self.starts = starts }

    /// Words, each of which has to be in it. `suggests`: for names, such as a person's.
    static func text(_ id: String, _ title: String, section: String = "", hint: String = partSay("Name", "Name"), suggests: Bool = true, read: @escaping @Sendable (Item) -> [String]) -> Self {
        var f = Self(id, title, section, .text { _ in read }, .contains); f.hint = hint; f.suggests = suggests; return f
    }
    static func choice(_ id: String, _ title: String, section: String = "", order: PartFilterOrder = .name, name: @escaping @Sendable (String) -> String = { $0 }, gather: @escaping PartFilterRead<Item, [String]>) -> Self {
        var f = Self(id, title, section, .choice(gather), .any); f.order = order; f.name = name; return f
    }
    static func choice(_ id: String, _ title: String, section: String = "", order: PartFilterOrder = .name, name: @escaping @Sendable (String) -> String = { $0 }, read: @escaping @Sendable (Item) -> [String]) -> Self {
        choice(id, title, section: section, order: order, name: name, gather: { _ in read })
    }
    /// What has no value is neither long nor short: it fits no rule about it.
    static func number(_ id: String, _ title: String, section: String = "", unit: String = "", usual: Double, step: Double = 1, range: ClosedRange<Double> = 0...100_000, starts: PartFilterRule.Test = .atLeast,
                       offered: (@Sendable (Item) -> Bool)? = nil, gather: @escaping PartFilterRead<Item, Double?>) -> Self {
        var f = Self(id, title, section, .number(gather), starts); f.unit = unit; f.usual = usual; f.step = step; f.range = range; f.offered = offered; return f
    }
    static func number(_ id: String, _ title: String, section: String = "", unit: String = "", usual: Double, step: Double = 1, range: ClosedRange<Double> = 0...100_000, starts: PartFilterRule.Test = .atLeast,
                       offered: (@Sendable (Item) -> Bool)? = nil, read: @escaping @Sendable (Item) -> Double?) -> Self {
        number(id, title, section: section, unit: unit, usual: usual, step: step, range: range, starts: starts, offered: offered, gather: { _ in read })
    }
    static func date(_ id: String, _ title: String, section: String = "", isNeverOld: Bool = false, gather: @escaping PartFilterRead<Item, Date?>) -> Self {
        var f = Self(id, title, section, .date(gather), .within); f.usual = 3; f.range = 1...10_000; f.isNeverOld = isNeverOld; return f
    }
    static func date(_ id: String, _ title: String, section: String = "", isNeverOld: Bool = false, read: @escaping @Sendable (Item) -> Date?) -> Self { date(id, title, section: section, isNeverOld: isNeverOld, gather: { _ in read }) }
    /// `offered`: for something that could be so even if nothing in the list is, such as downloaded.
    static func flag(_ id: String, _ title: String, section: String = "", offered: (@Sendable (Item) -> Bool)? = nil, gather: @escaping PartFilterRead<Item, Bool>) -> Self {
        var f = Self(id, title, section, .flag(gather), .yes); f.offered = offered; return f
    }
    static func flag(_ id: String, _ title: String, section: String = "", offered: (@Sendable (Item) -> Bool)? = nil, read: @escaping @Sendable (Item) -> Bool) -> Self { flag(id, title, section: section, offered: offered, gather: { _ in read }) }

    var newRule: PartFilterRule { PartFilterRule(id, starts, number: usual) }

    /// In one line, for its chip.
    func summary(_ rule: PartFilterRule) -> String {
        let start = title + " " + rule.test.title + " "
        switch rule.shape {
        case .group: return ""
        case .flag: return rule.test == .yes ? title : partSay("Not: %@", "Nicht: %@", title)
        case .text: return start + partSay("“%@”", "«%@»", rule.text.trimmingCharacters(in: .whitespaces))
        case .choice: return start + Self.either(rule.values.map(name).sorted())
        case .number: return start + PartFilterRule.plain(rule.number) + (unit.isEmpty ? "" : " " + unit)
        case .date:
            let n = Int(rule.number), isIn = rule.test == .within
            guard n == 1 else { return start + "\(n) " + rule.span.title(n) }
            // One month is «the last month», not «the last 1 month».
            let one = switch rule.span {
            case .days: isIn ? partSay("in the last day", "am letzten Tag") : partSay("not in the last day", "nicht am letzten Tag")
            case .weeks: isIn ? partSay("in the last week", "in der letzten Woche") : partSay("not in the last week", "nicht in der letzten Woche")
            case .months: isIn ? partSay("in the last month", "im letzten Monat") : partSay("not in the last month", "nicht im letzten Monat")
            case .years: isIn ? partSay("in the last year", "im letzten Jahr") : partSay("not in the last year", "nicht im letzten Jahr")
            }
            return title + " " + one
        }
    }
    /// "Jazz, Soul or Funk"
    static func either(_ names: [String]) -> String {
        names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " " + partSay("or", "oder") + " " + names.last!
    }

    /// The question of a rule, ready to be put to every item.
    @MainActor func test(_ rule: PartFilterRule, _ items: [Item]) -> @Sendable (Item) -> Bool {
        switch reading {
        case .flag(let read): let read = read(items); return { read($0) == (rule.test == .yes) }
        case .text(let read):
            let read = read(items), words = rule.text.split(separator: " ")
            return { item in read(item).contains { name in words.allSatisfy { name.localizedStandardContains($0) } } == (rule.test == .contains) }
        case .choice(let read): let read = read(items); return { rule.values.isDisjoint(with: read($0)) == (rule.test == .none) }
        case .number(let read):
            let read = read(items), wanted = rule.number
            return { item in read(item).map { rule.test == .atMost ? $0 <= wanted : rule.test == .exactly ? abs($0 - wanted) < 0.05 : $0 >= wanted } ?? false }
        case .date(let read):
            let read = read(items), now = Date(), since = now.addingTimeInterval(-rule.number * Double(rule.span.rawValue) * 86400), end = now.addingTimeInterval(86400)
            return { item in read(item).map { rule.test == .within ? $0 >= since && $0 <= end : $0 < since } ?? (rule.test == .before && isNeverOld) }
        }
    }
}

/// Everything an app's lists can be filtered by. Cheap to make: write it as a computed property, so words and settings are always the current ones.
@MainActor struct PartFilterKit<Item: Sendable> {
    var groups: [PartFilterGroup<Item>]
    var fields: [PartFilterField<Item>]
    var saved: PartSavedFilters
    /// Below "Rules" while there are none: what they are good for in this app.
    var hint: String
    /// Whether a group can say that none of its rules fits. Not for rules that go to a server without a word for it.
    var hasNone = true
    /// Something was chosen: for an app that lets it be felt.
    var felt: () -> Void

    init(groups: [PartFilterGroup<Item>], fields: [PartFilterField<Item>], saved: PartSavedFilters? = nil,
         hint: String = partSay("For everything else: numbers, names, dates and more.", "Für alles andere: Zahlen, Namen, Daten und mehr."), felt: @escaping () -> Void = {}) {
        self.groups = groups; self.fields = fields; self.saved = saved ?? .none; self.hint = hint; self.felt = felt
    }

    func field(_ rule: PartFilterRule) -> PartFilterField<Item>? { fields.first { $0.id == rule.field && $0.starts.shape == rule.shape } }
    /// Filled in, and about something this app has.
    private func counts(_ rule: PartFilterRule) -> Bool { rule.shape == .group ? rule.rules.contains(where: counts) : rule.isReady && field(rule) != nil }
    private func rules(_ filter: PartFilter) -> [PartFilterRule] { filter.rules.filter(counts) }
    private func test(_ rule: PartFilterRule, _ items: [Item]) -> @Sendable (Item) -> Bool {
        guard rule.shape == .group else {
            guard let field = field(rule) else { return { _ in true } }
            return field.test(rule, items)
        }
        let tests = rule.rules.filter(counts).map { test($0, items) }
        return switch rule.test {
        case .allOf: { item in tests.allSatisfy { $0(item) } }
        case .noneOf: { item in !tests.contains { $0(item) } }
        default: { item in tests.contains { $0(item) } }
        }
    }
    /// In one line, for its chip: "Genre is Jazz or Year is at least 1990". A group in a group stands in brackets.
    func summary(_ rule: PartFilterRule, isInside: Bool = false) -> String {
        guard rule.shape == .group else { return field(rule)?.summary(rule) ?? "" }
        let parts = rule.rules.filter(counts).map { summary($0, isInside: true) }
        let text = parts.joined(separator: " " + (rule.test == .allOf ? partSay("and", "und") : partSay("or", "oder")) + " ")
        if rule.test == .noneOf { return partSay("not (%@)", "nicht (%@)", text) }
        return isInside && parts.count > 1 ? "(" + text + ")" : text
    }
    /// How many are on. What was chosen in a group this app no longer has, or has switched off, doesn't count and doesn't filter.
    func count(_ filter: PartFilter) -> Int { groups.reduce(0) { $0 + filter[$1.id].count } + rules(filter).count }
    func isOn(_ filter: PartFilter) -> Bool { count(filter) > 0 }

    func apply(_ filter: PartFilter, _ items: [Item]) -> [Item] { plan(filter, items)(items) }
    /// The same for a list so long that it's better done in the background: what has to be gathered on the main thread is, and the rest can be run anywhere.
    func plan(_ filter: PartFilter, _ items: [Item]) -> @Sendable ([Item]) -> [Item] {
        guard isOn(filter) else { return { $0 } }
        let picks = groups.filter { !filter[$0.id].isEmpty }.map { group in (group, filter[group.id], group.read(items)) }
        let tests = rules(filter).map { test($0, items) }
        return { [any = filter.anyRule] items in
            items.filter { item in
                for (group, chosen, read) in picks where !group.holds(read(item), chosen) { return false }
                return tests.isEmpty || (any ? tests.contains { $0(item) } : tests.allSatisfy { $0(item) })
            }
        }
    }

    /// The filters that are on, as chips to take away one by one. `isOr`: it, or the one before it.
    struct Chip: Identifiable { let id: String, title: String; var isOr = false; let remove: (inout PartFilter) -> Void }
    func chips(_ filter: PartFilter) -> [Chip] {
        groups.flatMap { group in group.order.sort(filter[group.id].sorted()).map { value in Chip(id: group.id + "\u{1}" + value, title: group.chip(value)) { $0[group.id].remove(value) } } }
            // By their place: read from its JSON, a filter's rules have no lasting id.
            + rules(filter).enumerated().map { i, it in Chip(id: "rule \(i) \(it.field)", title: summary(it), isOr: filter.anyRule && i > 0) { f in f.rules.firstIndex(of: it).map { _ = f.rules.remove(at: $0) } } }
    }
}

/// Filters kept under a name, the same in every list. An app that syncs its settings syncs `key` with them and calls `reread()` when it changed.
@MainActor final class PartSavedFilters: ObservableObject {
    /// For an app that doesn't keep any.
    static let none = PartSavedFilters(isOff: true)
    struct One: Codable, Hashable, Identifiable { var id = UUID().uuidString; var name: String; var filter: String }
    @Published private(set) var all: [One] = []
    let isOff: Bool
    private let key: () -> String, defaults: UserDefaults

    /// `key` is asked each time, for an app where everyone has filters of their own.
    init(defaults: UserDefaults = .standard, key: @escaping () -> String) { self.key = key; self.defaults = defaults; isOff = false; all = kept }
    private init(isOff: Bool) { self.isOff = isOff; key = { "" }; defaults = .standard }

    private var kept: [One] { defaults.data(forKey: key()).flatMap { try? JSONDecoder().decode([One].self, from: $0) } ?? [] }
    /// Someone else uses the app now, or another device changed them.
    func reread() { let now = kept; if !isOff, now != all { all = now } }
    private func change(_ edit: (inout [One]) -> Void) {
        guard !isOff else { return }
        edit(&all)
        defaults.set(all.isEmpty ? nil : try? JSONEncoder().encode(all), forKey: key())
    }
    /// Under a name that's there already, it takes its place.
    func keep(_ filter: PartFilter, as name: String) {
        change { all in
            if let i = all.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) { all[i].filter = filter.rawValue } else { all.append(One(name: name, filter: filter.rawValue)) }
        }
    }
    func remove(_ one: One) { change { $0.removeAll { $0.id == one.id } } }
}

// MARK: - On the page

/// Opens the panel. It looks like the app's other buttons: give it the same `.buttonStyle` as the sorting beside it.
/// Mac: a symbol and "Filter", with the number of filters that are on. iPhone and iPad: the symbol alone, for a round button, with that number on its edge.
struct PartFilterButton<Item: Sendable>: View {
    @Binding var filter: PartFilter
    let items: [Item]
    let kit: PartFilterKit<Item>
    /// Groups whose chips aren't offered here, because tabs above the list already do that.
    var hidden: Set<String> = []
    /// The symbol alone on the Mac too, where there's little room.
    var isCompact = false
    /// For an app that opens the panel itself, with a menu item or a shortcut.
    var isOpen: Binding<Bool>?
    @StateObject private var own = PartFilterFlag()
    #if os(iOS)
    private var isRound: Bool { true }
    #else
    private var isRound: Bool { isCompact }
    #endif

    var body: some View {
        let count = kit.count(filter), open = isOpen ?? $own.isOn
        let name = count == 0 ? partSay("Filter", "Filter") : count == 1 ? partSay("1 Filter", "1 Filter") : partSay("%@ Filters", "%@ Filter", "\(count)")
        Button { open.wrappedValue.toggle() } label: {
            if isRound { Image(systemName: "line.3.horizontal.decrease") }
            else { HStack(spacing: 6) { Image(systemName: count > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"); Text(name).contentTransition(.numericText()) } }
        }
        // On the button and not in it: on glass, a number that came later had its place, but stayed invisible.
        .overlay(alignment: .topTrailing) {
            if isRound, count > 0 {
                Text("\(count)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(PartSolid(isText: true))
                    .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18).background(PartSolid(), in: .capsule)
                    .offset(x: 5, y: -5).allowsHitTesting(false).transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .help(partSay("Show only some of them", "Nur einen Teil davon zeigen"))
        .accessibilityLabel(name)
        #if os(macOS)
        .popover(isPresented: open, arrowEdge: .bottom) { panel }
        #else
        .popover(isPresented: open, arrowEdge: .top) { panel }
        #endif
    }
    private var panel: some View { PartFilterPanel(kept: $filter, items: items, kit: kit, hidden: hidden).buttonStyle(.automatic).presentationCompactAdaptation(.sheet) }
}

/// What the panel holds, without the panel: for a page of its own about a filter, such as the rules of a playlist. It scrolls with the page it's on.
struct PartFilterFields<Item: Sendable>: View {
    @Binding var filter: PartFilter
    let items: [Item]
    let kit: PartFilterKit<Item>
    /// Groups that make no sense there.
    var hidden: Set<String> = []
    var body: some View { PartFilterPanel(kept: $filter, items: items, kit: kit, hidden: hidden, isInline: true) }
}

/// The filters that are on, each with a way to take it away. Takes no room while there are none.
struct PartFilterChips<Item: Sendable>: View {
    @Binding var filter: PartFilter
    let kit: PartFilterKit<Item>
    var body: some View {
        let chips = kit.chips(filter)
        if !chips.isEmpty {
            PartFlow {
                ForEach(chips) { chip in
                    // The word stays with what follows it, on the same line.
                    HStack(spacing: 8) {
                        if chip.isOr { Text(partSay("or", "oder")).font(.system(size: 12)).foregroundStyle(.secondary).padding(.leading, 2) }
                        Button { kit.felt(); withAnimation(.smooth(duration: 0.3)) { chip.remove(&filter) } } label: {
                            HStack(spacing: 5) { Text(chip.title).lineLimit(1); Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.secondary) }
                                .font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).frame(height: 24).modifier(PartChipGlass()).contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(partSay("Remove filter %@", "Filter «%@» entfernen", chip.title))
                    }
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
        }
    }
}
private struct PartChipGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, iOS 26, *) { content.glassEffect(.regular.interactive(), in: .capsule) } else { content.background(.primary.opacity(0.08), in: .capsule) }
    }
}

/// Everything filtered away. `text`: in the app's own words, such as "No album here fits all those filters."
struct PartFilterEmpty: View {
    @Binding var filter: PartFilter
    var text: String?
    var body: some View {
        ContentUnavailableView { Label(partSay("Nothing Fits", "Nichts passt"), systemImage: "line.3.horizontal.decrease") } description: {
            Text(text ?? partSay("Nothing here fits all those filters.", "Nichts hier passt zu all diesen Filtern."))
        } actions: { Button(partSay("Clear Filters", "Filter löschen")) { withAnimation(.smooth(duration: 0.3)) { filter = PartFilter() } } }
            // In the middle of the page, also in one whose things stand on the left.
            .frame(maxWidth: .infinity).padding(.top, 40)
    }
}

// MARK: - The panel

@MainActor private final class PartFilterFlag: ObservableObject { @Published var isOn = false }

/// Black on light, white on dark. `.primary` turns to nothing on a popover's glass.
private struct PartSolid: ShapeStyle {
    var isText = false
    func resolve(in environment: EnvironmentValues) -> Color { (environment.colorScheme == .dark) != isText ? .white : .black }
}

@MainActor private final class PartFilterState: ObservableObject {
    /// What's being put together. The list's own is read from its JSON each time: rules would be new ones after every letter, and those with nothing
    /// filled in yet aren't in it at all.
    @Published var filter: PartFilter
    @Published var choices = PartFilterChoices()
    @Published var isNaming = false
    @Published var name = ""
    /// Groups with all their chips.
    @Published var opened: Set<String> = []
    /// Of everything in it: a popover asks for its size before the choices are there.
    @Published var height: CGFloat = 400
    init(_ filter: PartFilter) { self.filter = filter }
}

private enum PartFilterAsk<Item: Sendable>: Sendable { case names(@Sendable (Item) -> [String]), options(@Sendable (Item) -> [String], PartFilterOrder), any(@Sendable (Item) -> Bool) }

/// What this list has, most common first.
private struct PartFilterChoices: Sendable {
    var groups: [String: [String]] = [:]
    /// Of rules: which say something here, what there is to choose from, and names to suggest.
    var fields: Set<String> = [], options: [String: [String]] = [:], names: [String: [String]] = [:]

    static func common(_ values: [String], _ limit: Int) -> [String] {
        var counts: [String: Int] = [:]
        for v in values where !v.isEmpty { counts[v, default: 0] += 1 }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }
    /// The questions are put together on the main thread and asked in the background.
    @MainActor static func ask<Item: Sendable>(_ kit: PartFilterKit<Item>, _ items: [Item]) async -> Self {
        let groups = kit.groups.map { ($0.id, $0.limit, $0.read(items)) }
        let fields = kit.fields.map { field -> (String, PartFilterAsk<Item>) in
            if let offered = field.offered { return (field.id, .any(offered)) }
            switch field.reading {
            case .text(let read):
                let read = read(items)
                return (field.id, field.suggests ? .names(read) : .any { !read($0).isEmpty })
            case .choice(let read): return (field.id, .options(read(items), field.order))
            case .number(let read): let read = read(items); return (field.id, .any { read($0) != nil })
            case .date(let read): let read = read(items); return (field.id, .any { read($0) != nil })
            case .flag(let read): return (field.id, .any(read(items)))
            }
        }
        return await Task.detached(priority: .userInitiated) {
            var c = Self()
            for (id, limit, read) in groups { c.groups[id] = common(items.flatMap(read), limit) }
            for (id, ask) in fields {
                switch ask {
                case .any(let test): if items.contains(where: test) { c.fields.insert(id) }
                case .names(let read): let found = common(items.flatMap(read), 5000); if !found.isEmpty { c.fields.insert(id); c.names[id] = found }
                case .options(let read, let order):
                    // Everything the same: nothing to tell apart.
                    let found = common(items.flatMap(read), 200); if found.count > 1 { c.fields.insert(id); c.options[id] = order.sort(found) }
                }
            }
            return c
        }.value
    }
}

private struct PartFilterPanel<Item: Sendable>: View {
    @Binding var kept: PartFilter
    let items: [Item]
    let kit: PartFilterKit<Item>
    let hidden: Set<String>
    let isInline: Bool
    @ObservedObject private var saved: PartSavedFilters
    @StateObject private var state: PartFilterState
    @FocusState private var namesIt: Bool
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var across
    private var isSheet: Bool { across == .compact }
    #else
    private let isSheet = false
    #endif

    init(kept: Binding<PartFilter>, items: [Item], kit: PartFilterKit<Item>, hidden: Set<String>, isInline: Bool = false) {
        _kept = kept; self.items = items; self.kit = kit; self.hidden = hidden; self.isInline = isInline; saved = kit.saved
        _state = StateObject(wrappedValue: PartFilterState(kept.wrappedValue))
    }
    private var filter: PartFilter { state.filter }

    var body: some View {
        Group {
            if isInline { parts } else {
                ScrollView {
                    parts.padding(20).padding(.top, isSheet ? 8 : 0).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { state.height = $0 }
                }
                .modifier(PartFilterSize(isSheet: isSheet, height: state.height))
            }
        }
        // What has a size of its own grows with `PartGrows`, the buttons and fields up to about the same.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onChange(of: state.filter) { if !filter.isLike(kept) { withAnimation(.smooth(duration: 0.3)) { kept = filter } } }
        // Taken away on the page, where its chips are.
        .onChange(of: kept) { if !kept.isLike(filter) { withAnimation(.smooth(duration: 0.3)) { state.filter = kept } } }
        .task(id: items.count) { state.choices = await PartFilterChoices.ask(kit, items) }
    }

    private var parts: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !isInline { heading }
            if !saved.all.isEmpty { keptOnes }
            if state.isNaming { nameField }
            ForEach(kit.groups.filter { $0.style == .segments && !hidden.contains($0.id) }) { segments($0) }
            // Before the chips: below them, in a list with many, nobody would find out that there are rules.
            if !kit.fields.isEmpty { rules }
            ForEach(kit.groups.filter { $0.style != .segments && $0.beside == nil && !hidden.contains($0.id) }) { chips($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Head

    private var heading: some View {
        HStack(spacing: 14) {
            Text(partSay("Filter", "Filter")).modifier(PartGrows(size: isSheet ? 20 : 15, weight: .bold)).accessibilityAddTraits(.isHeader)
            if kit.isOn(filter) {
                Text(partSay("%@ of ", "%@ von ", "\(kit.apply(filter, items).count)") + "\(items.count)").modifier(PartGrows(size: 12)).foregroundStyle(.secondary).monospacedDigit().contentTransition(.numericText())
            }
            Spacer()
            if kit.isOn(filter) {
                if !saved.isOff, !state.isNaming, !saved.all.contains(where: isOn) {
                    Button(partSay("Save…", "Sichern …")) { withAnimation(.smooth(duration: 0.25)) { state.name = suggestion; state.isNaming = true }; namesIt = true }.buttonStyle(.borderless)
                }
                Button(partSay("Clear All", "Alle entfernen")) { change { $0 = PartFilter() }; state.isNaming = false }.buttonStyle(.borderless)
            }
        }
        .lineLimit(1)
    }

    /// What it does, short.
    private var suggestion: String { kit.chips(filter).prefix(2).map(\.title).joined(separator: ", ") }
    private func isOn(_ one: PartSavedFilters.One) -> Bool { PartFilter(rawValue: one.filter)?.isLike(filter) ?? false }

    private var nameField: some View {
        HStack(spacing: 8) {
            TextField(partSay("Name", "Name"), text: $state.name).textFieldStyle(.roundedBorder).focused($namesIt).onSubmit(keep).submitLabel(.done)
            Button(partSay("Cancel", "Abbrechen")) { withAnimation(.smooth(duration: 0.25)) { state.isNaming = false } }.buttonStyle(.borderless)
            Button(partSay("Save", "Sichern"), action: keep).buttonStyle(.borderless).fontWeight(.semibold).disabled(state.name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .transition(.opacity)
    }
    private func keep() {
        let name = state.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        kit.felt()
        withAnimation(.smooth(duration: 0.25)) { saved.keep(filter, as: name); state.isNaming = false }
    }

    private var keptOnes: some View {
        titled(partSay("Saved", "Gesichert")) {
            ForEach(saved.all) { one in
                let on = isOn(one)
                PartChipButton(title: one.name, on: on) { change { $0 = on ? PartFilter() : PartFilter(rawValue: one.filter) ?? $0 } }
                    .contextMenu {
                        if kit.isOn(filter), !on { Button(partSay("Replace with Current Filter", "Durch aktuellen Filter ersetzen"), systemImage: "arrow.triangle.2.circlepath") { withAnimation(.smooth(duration: 0.25)) { saved.keep(filter, as: one.name) } } }
                        Button(partSay("Delete", "Löschen"), systemImage: "trash", role: .destructive) { withAnimation(.smooth(duration: 0.25)) { saved.remove(one) } }
                    }
            }
        }
    }

    // MARK: Chips

    private func change(_ edit: (inout PartFilter) -> Void) {
        kit.felt()
        withAnimation(.smooth(duration: 0.3)) { edit(&state.filter) }
    }

    private func titled<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).modifier(PartGrows(size: 12, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            PartFlow { content() }
        }
    }

    @ViewBuilder private func segments(_ group: PartFilterGroup<Item>) -> some View {
        let options = options(group).all
        if options.count > 1 || !filter[group.id].isEmpty {
            Picker(group.title, selection: Binding(get: { filter[group.id].first ?? "" }, set: { value in change { $0[group.id] = value.isEmpty ? [] : [value] } })) {
                Text(partSay("All", "Alle")).tag("")
                ForEach(options, id: \.self) { Text(group.name($0)).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
        }
    }

    /// All of a group in their order, and the commonest of them. What's on from a saved filter or an earlier visit is always there to be taken away, even if nothing here has it.
    private func options(_ group: PartFilterGroup<Item>) -> (all: [String], few: [String]) {
        let found = state.choices.groups[group.id] ?? [], chosen = filter[group.id]
        let few = Set(found.prefix(group.shown)).union(chosen), all = group.order.sort(found + chosen.subtracting(found).sorted())
        // "More" for one or two would take as much room as they do.
        return (all, all.count <= few.count + 2 ? all : all.filter(few.contains))
    }

    @ViewBuilder private func chips(_ group: PartFilterGroup<Item>) -> some View {
        let options = options(group), isOpen = state.opened.contains(group.id), chosen = filter[group.id]
        let others = kit.groups.filter { $0.beside == group.id }.map { ($0, self.options($0).all) }
        // One that everything has tells nothing apart.
        if options.all.count + others.reduce(0, { $0 + $1.1.count }) > 1 || !chosen.isEmpty || others.contains(where: { !filter[$0.0.id].isEmpty }) {
            titled(group.title) {
                ForEach(isOpen ? options.all : options.few, id: \.self) { value in
                    PartChipButton(title: group.name(value), on: chosen.contains(value)) { change { $0.toggle(value, in: group.id, only: group.style == .one) } }
                }
                ForEach(others, id: \.0.id) { other, values in
                    ForEach(values, id: \.self) { value in PartChipButton(title: other.name(value), on: filter[other.id].contains(value)) { change { $0.toggle(value, in: other.id, only: other.style == .one) } } }
                }
                if options.all.count > options.few.count {
                    Button(isOpen ? partSay("Fewer", "Weniger") : partSay("%@ More", "%@ weitere", "\(options.all.count - options.few.count)")) {
                        withAnimation(.smooth(duration: 0.3)) { state.opened.formSymmetricDifference([group.id]) }
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).modifier(PartGrows(size: PartChipButton.size)).padding(.horizontal, 6).frame(height: PartChipButton.height)
                }
            }
        }
    }

    // MARK: Rules

    private var rules: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(partSay("Rules", "Regeln")).modifier(PartGrows(size: 12, weight: .semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                Spacer()
                PartAddRule(kit: kit, choices: state.choices, group: filter.rules.isEmpty ? nil : filter.anyRule ? .allOf : .anyOf) { rule in change { $0.rules.append(rule) } }
            }
            PartRuleList(rules: $state.filter.rules, isAny: Binding(get: { filter.anyRule }, set: { any in change { $0.anyRule = any } }), kit: kit, choices: state.choices, depth: 0)
            if filter.rules.isEmpty { Text(kit.hint).modifier(PartGrows(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// The fields a rule can be about: only what says something about this list. `group`: they can also be the first of a new group.
private struct PartRuleMenu<Item: Sendable>: View {
    let kit: PartFilterKit<Item>, choices: PartFilterChoices
    var group: PartFilterRule.Test?
    let pick: (PartFilterRule) -> Void

    var body: some View {
        list(pick)
        if let group {
            Section {
                Menu(partSay("Group of Rules", "Gruppe von Regeln"), systemImage: "curlybraces") { list { pick(.group(group, [$0])) } }
            }
        }
    }
    private func list(_ pick: @escaping (PartFilterRule) -> Void) -> some View {
        let fields = kit.fields.filter { choices.fields.contains($0.id) }
        var sections: [String] = []
        for f in fields where !sections.contains(f.section) { sections.append(f.section) }
        return ForEach(sections, id: \.self) { section in
            Section(section) { ForEach(fields.filter { $0.section == section }) { field in Button(field.title) { pick(field.newRule) } } }
        }
    }
}

private struct PartAddRule<Item: Sendable>: View {
    let kit: PartFilterKit<Item>, choices: PartFilterChoices
    let group: PartFilterRule.Test?
    let add: (PartFilterRule) -> Void
    var body: some View {
        Menu { PartRuleMenu(kit: kit, choices: choices, group: group, pick: add) } label: {
            Label(partSay("Add Rule", "Regel hinzufügen"), systemImage: "plus").modifier(PartGrows(size: PartChipButton.size, weight: .medium))
                .padding(.horizontal, 12).frame(height: PartChipButton.height).background(.primary.opacity(0.08), in: .capsule).contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}

/// Rules below each other, with "and" or "or" between them. All words of one list are the same: "a and b or c" could mean two things. For that there are groups.
private struct PartRuleList<Item: Sendable>: View {
    @Binding var rules: [PartFilterRule]
    @Binding var isAny: Bool
    let kit: PartFilterKit<Item>, choices: PartFilterChoices
    let depth: Int
    /// Rules of which none may fit: there's always an "or" between them.
    var isFixed = false
    /// A group in a group in a group: nobody could read any further, and there's no room for it.
    private var group: PartFilterRule.Test? { depth < 2 ? (isAny ? .allOf : .anyOf) : nil }

    var body: some View {
        // One about something this app doesn't have is kept, but not shown.
        let shown = rules.filter { $0.shape == .group || kit.field($0) != nil }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { rule in
                VStack(alignment: .leading, spacing: 0) {
                    if rule.id != shown.first?.id { link }
                    row(rule)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }

    @ViewBuilder private var link: some View {
        let word = isAny ? partSay("or", "oder") : partSay("and", "und"), size = PartChipButton.size
        if isFixed { Text(word).modifier(PartGrows(size: size)).foregroundStyle(.secondary).padding(.horizontal, 14).frame(height: PartChipButton.height) }
        else {
            Menu {
                Picker("", selection: $isAny) {
                    Text(partSay("and: all have to fit", "und: alle müssen passen")).tag(false)
                    Text(partSay("or: one is enough", "oder: eine genügt")).tag(true)
                }
                .pickerStyle(.inline).labelsHidden()
            } label: { PartRuleWord(word, size: size).padding(.horizontal, 14).frame(height: PartChipButton.height).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }

    @ViewBuilder private func row(_ rule: PartFilterRule) -> some View {
        // By its id: a rule that's just been taken away is still asked for a moment.
        let kept = Binding(get: { rules.first { $0.id == rule.id } ?? rule }, set: { new in if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i] = new } })
        let add = { (new: PartFilterRule) in change { $0.insert(new, at: ($0.firstIndex { $0.id == rule.id } ?? $0.count - 1) + 1) } }
        let remove = { change { $0.removeAll { $0.id == rule.id } } }
        if rule.shape == .group { PartRuleGroup(rule: kept, kit: kit, choices: choices, depth: depth + 1, remove: remove) }
        else if let field = kit.field(rule) {
            PartRuleRow(rule: kept, field: field, options: choices.options[field.id] ?? [], names: choices.names[field.id] ?? [], felt: kit.felt,
                        fields: { pick in PartRuleMenu(kit: kit, choices: choices, pick: pick) }, more: PartRuleMenu(kit: kit, choices: choices, group: group, pick: add), remove: remove)
        }
    }
    private func change(_ edit: (inout [PartFilterRule]) -> Void) { kit.felt(); withAnimation(.smooth(duration: 0.3)) { edit(&rules) } }
}

/// Rules that count as one.
private struct PartRuleGroup<Item: Sendable>: View {
    @Binding var rule: PartFilterRule
    let kit: PartFilterKit<Item>, choices: PartFilterChoices
    let depth: Int
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Menu {
                    Picker("", selection: Binding(get: { rule.test }, set: { test in kit.felt(); withAnimation(.smooth(duration: 0.25)) { rule.test = test } })) {
                        ForEach(rule.shape.tests.filter { kit.hasNone || $0 != .noneOf || rule.test == .noneOf }, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                } label: { PartRuleWord(rule.test.title, bold: true) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                Spacer(minLength: 0)
                PartRuleSign("xmark", partSay("Remove Group", "Gruppe entfernen"), action: remove)
            }
            .padding(.leading, 8).padding(.trailing, 6)
            // The last one gone, the group goes with it.
            PartRuleList(rules: Binding(get: { rule.rules }, set: { if $0.isEmpty { remove() } else { rule.rules = $0 } }),
                         isAny: Binding(get: { rule.test != .allOf }, set: { any in kit.felt(); withAnimation(.smooth(duration: 0.25)) { rule.test = any ? .anyOf : .allOf } }), kit: kit, choices: choices, depth: depth, isFixed: rule.test == .noneOf)
        }
        .padding(8)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 22))
    }
}

/// A small sign at the end of a rule.
private struct PartRuleSign: View {
    let symbol: String, name: String, action: () -> Void
    init(_ symbol: String, _ name: String, action: @escaping () -> Void) { self.symbol = symbol; self.name = name; self.action = action }
    static func label(_ symbol: String) -> some View {
        Image(systemName: symbol).modifier(PartGrows(size: 11, weight: .bold)).foregroundStyle(.secondary).frame(width: 26, height: 26).contentShape(Rectangle().inset(by: -4))
    }
    var body: some View { Button(action: action) { Self.label(symbol) }.buttonStyle(.plain).help(name).accessibilityLabel(name) }
}

private struct PartFilterSize: ViewModifier {
    let isSheet: Bool, height: CGFloat
    func body(content: Content) -> some View {
        #if os(iOS)
        // On an iPhone it covers half the page, so the list can be seen changing above it.
        if isSheet { content.presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium)).presentationBackground(.thickMaterial).scrollDismissesKeyboard(.interactively) }
        else { content.frame(width: 420, height: min(height, 640)) }
        #else
        content.frame(width: 420, height: min(height, 620))
        #endif
    }
}

/// A size of its own that follows the text size chosen in the system, within reason.
private struct PartGrows: ViewModifier {
    let size: CGFloat
    var weight = Font.Weight.regular
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 100
    func body(content: Content) -> some View {
        #if os(macOS)
        content.font(.system(size: size, weight: weight))
        #else
        content.font(.system(size: size * min(max(scale / 100, 0.88), 1.3), weight: weight))
        #endif
    }
}

private struct PartChipButton: View {
    let title: String
    let on: Bool
    let press: () -> Void
    #if os(macOS)
    static let height: CGFloat = 25, size: CGFloat = 12
    #else
    static let height: CGFloat = 32, size: CGFloat = 14
    #endif
    var body: some View {
        Button(action: press) {
            Text(title).modifier(PartGrows(size: Self.size, weight: on ? .semibold : .regular)).lineLimit(1)
                .padding(.horizontal, Self.height * 0.44).frame(height: Self.height)
                .background(Capsule().fill(on ? AnyShapeStyle(PartSolid()) : AnyShapeStyle(.primary.opacity(0.08))))
                .foregroundStyle(on ? AnyShapeStyle(PartSolid(isText: true)) : AnyShapeStyle(.primary))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A word of a rule with a menu behind it.
private struct PartRuleWord: View {
    let text: String, size: CGFloat, isBold: Bool
    #if os(macOS)
    static let usual: CGFloat = 13
    #else
    static let usual: CGFloat = 15
    #endif
    init(_ text: String, size: CGFloat = Self.usual, bold: Bool = false) { self.text = text; self.size = size; isBold = bold }
    var body: some View {
        HStack(spacing: 4) {
            Text(text).modifier(PartGrows(size: size, weight: isBold ? .semibold : .regular)).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").modifier(PartGrows(size: 8, weight: .semibold)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

/// One rule: what, how compared, with what.
private struct PartRuleRow<Item: Sendable>: View {
    @Binding var rule: PartFilterRule
    let field: PartFilterField<Item>
    let options: [String], names: [String]
    let felt: () -> Void
    let fields: (@escaping (PartFilterRule) -> Void) -> PartRuleMenu<Item>
    /// What can come after it.
    let more: PartRuleMenu<Item>
    let remove: () -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Menu { fields { new in guard new.field != field.id else { return }; withAnimation(.smooth(duration: 0.25)) { var new = new; new.id = rule.id; rule = new } } } label: { PartRuleWord(field.title, bold: true) }
                Menu {
                    Picker("", selection: $rule.test) { ForEach(field.starts.shape.tests, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
                } label: { PartRuleWord(rule.test.title) }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Menu { more } label: { PartRuleSign.label("plus") }.help(partSay("Another Rule After This One", "Noch eine Regel danach")).accessibilityLabel(partSay("Another Rule After This One", "Noch eine Regel danach"))
                    PartRuleSign("xmark", partSay("Remove Rule", "Regel entfernen"), action: remove)
                }
                .fixedSize()
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            value
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 11)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 14))
    }

    @ViewBuilder private var value: some View {
        switch field.starts.shape {
        case .flag, .group: EmptyView()
        case .choice:
            Menu {
                ForEach(options + rule.values.subtracting(options).sorted(), id: \.self) { option in
                    Toggle(field.name(option), isOn: Binding(get: { rule.values.contains(option) }, set: { _ in felt(); withAnimation(.smooth(duration: 0.3)) { rule.values.formSymmetricDifference([option]) } }))
                }
            } label: { PartRuleWord(rule.values.isEmpty ? partSay("Choose…", "Auswählen …") : PartFilterField<Item>.either(rule.values.map(field.name).sorted())).foregroundStyle(rule.values.isEmpty ? .secondary : .primary) }
                #if os(iOS)
                .menuActionDismissBehavior(.disabled)
                #endif
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        case .text:
            TextField(field.hint, text: $rule.text).textFieldStyle(.roundedBorder).focused($isTyping).autocorrectionDisabled()
            let near = suggestions
            if !near.isEmpty { PartFlow { ForEach(near, id: \.self) { name in PartChipButton(title: name, on: false) { felt(); rule.text = name; isTyping = false } } } }
        case .number:
            HStack(spacing: 8) {
                PartFilterNumber(number: $rule.number, step: field.step, range: field.range)
                if !field.unit.isEmpty { Text(field.unit).foregroundStyle(.secondary) }
            }
        case .date:
            HStack(spacing: 10) {
                PartFilterNumber(number: $rule.number, step: 1, range: field.range)
                Menu {
                    Picker("", selection: $rule.span) { ForEach(PartFilterRule.Span.allCases, id: \.self) { Text($0.title(Int(rule.number))).tag($0) } }.pickerStyle(.inline).labelsHidden()
                } label: { PartRuleWord(rule.span.title(Int(rule.number))) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
    }

    /// Names of the list as you type, whoever is in most of it first.
    private var suggestions: [String] {
        let words = rule.text.split(separator: " ")
        guard isTyping, rule.text.count > 1, !words.isEmpty else { return [] }
        let found = names.lazy.filter { name in words.allSatisfy { name.localizedStandardContains($0) } }.prefix(4)
        return found.contains(rule.text) ? [] : Array(found)
    }
}

/// A number to type, or to change step by step.
private struct PartFilterNumber: View {
    @Binding var number: Double
    let step: Double
    let range: ClosedRange<Double>
    @FocusState private var isTyping: Bool
    @ScaledMetric(relativeTo: .body) private var wide: CGFloat = 84

    var body: some View {
        HStack(spacing: 6) {
            TextField("", value: Binding(get: { number }, set: { number = min(max($0, range.lowerBound), range.upperBound) }), format: .number.grouping(.never).precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).monospacedDigit().focused($isTyping)
                #if os(iOS)
                .frame(width: min(max(wide, 74), 110)).keyboardType(.decimalPad)
                // What's typed takes the number's place, instead of standing in front of it.
                .onChange(of: isTyping) { if isTyping { Task { try? await Task.sleep(for: .milliseconds(50)); UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) } } }
                #else
                .frame(width: 64)
                #endif
            Stepper("", value: $number, in: range, step: step).labelsHidden()
        }
    }
}

/// Lines of chips that wrap like words.
struct PartFlow: Layout {
    var spacing: CGFloat = 6
    /// Longer than a whole line, it's cut off there.
    private static func size(_ view: LayoutSubview, _ width: CGFloat) -> CGSize {
        let size = view.sizeThatFits(.unspecified)
        return size.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : size
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = Self.size(view, width)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing; line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = Self.size(view, bounds.width)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; line = max(line, size.height)
        }
    }
}
