import SwiftUI

// The look every app shares: measures, the card, words and dates. Part of AppParts: change it there, never inside an app.

/// All measures in one place. A change here changes every card in every app.
enum PartStyle {
    #if os(macOS)
    static let radius: CGFloat = 14, inset: CGFloat = 14, rowHeight: CGFloat = 42, icon: CGFloat = 24
    static let column: CGFloat = 580, margin: CGFloat = 22, gap: CGFloat = 26
    #else
    static let radius: CGFloat = 22, inset: CGFloat = 18, rowHeight: CGFloat = 52, icon: CGFloat = 28
    static let column: CGFloat = 620, margin: CGFloat = 16, gap: CGFloat = 28
    #endif
    /// Mac: the card is a touch darker (or lighter) than the page and has a fine outline. Always both.
    static let fill = 0.045, outline = 0.09
}

extension View {
    /// The one card. For rows use `PartCard`, which has this built in.
    /// iPhone and iPad: as in Apple's Settings, a plain card on a grey page, without an outline.
    func partCard() -> some View { modifier(PartCardLook()) }
}

private struct PartCardLook: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: PartStyle.radius, style: .continuous)
    #if os(macOS)
    func body(content: Content) -> some View {
        // Rows that come or open up are uncovered as the card grows. Without this they lay over the note below it for a moment.
        content.clipShape(shape).background(Color.primary.opacity(PartStyle.fill), in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(PartStyle.outline)).allowsHitTesting(false) }
    }
    #else
    @Environment(\.partIsOnPage) private var isOnPage
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        // On a page of the app's own, which can be white, the system's card would be white on white. There it is a light grey.
        // Rows that come or open up are uncovered as the card grows. Without this they lay over the note below it for a moment.
        content.clipShape(shape).background(Color(uiColor: isOnPage ? .secondarySystemGroupedBackground : .tertiarySystemFill), in: shape)
            // Only for people who asked for more contrast in the system settings.
            .overlay { if contrast == .increased { shape.strokeBorder(Color.primary.opacity(0.4)).allowsHitTesting(false) } }
    }
    #endif
}

#if os(iOS)
private struct PartIsOnPage: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The card stands on the grey ground of a `PartPage`.
    fileprivate(set) var partIsOnPage: Bool { get { self[PartIsOnPage.self] } set { self[PartIsOnPage.self] = newValue } }
}
extension View {
    /// The grey ground of a settings page. In a sheet the system lets the first page shine through and paints the pages opened from it; with this, all are the same.
    func partGround() -> some View { environment(\.partIsOnPage, true).background(Color(uiColor: .systemGroupedBackground), ignoresSafeAreaEdges: .all) }
}
#endif

// MARK: - Words

/// The library's own words, in English and German. Another language looks the English one up in the app's own translations.
func partSay(_ english: String, _ german: String) -> String {
    switch AppScreenWords.language {
    case "de": german
    case "en": english
    default: Bundle.main.localizedString(forKey: english, value: english, table: nil)
    }
}

/// The same with a name or number in it: `partSay("Released %@", "Erschienen am %@", day)`.
func partSay(_ english: String, _ german: String, _ value: String) -> String { partSay(english, german).replacingOccurrences(of: "%@", with: value) }

extension LocalizedStringResource {
    /// For text that is translated already, or that never is, such as a person's name.
    static func ready(_ text: String) -> LocalizedStringResource { "\(text)" }
    var text: String { String(localized: self) }
}

// MARK: - Dates and times

/// The same everywhere: 28.12.2026 and 14:05. Only if the system is set to a 12-hour clock is it 2:05 PM.
/// Never use `.formatted(date:time:)` or `dateStyle` for something the user reads: they change with the region.
enum PartDate {
    static func day(_ date: Date) -> String { string(date, "dd.MM.yyyy") }
    static func time(_ date: Date) -> String { string(date, uses12Hours ? "h:mm a" : "HH:mm") }
    static func dayAndTime(_ date: Date) -> String { day(date) + ", " + time(date) }
    /// Mon, 28.12.2026, or with `long` Monday, 28.12.2026
    static func weekday(_ date: Date, long: Bool = false) -> String { string(date, long ? "EEEE" : "EEE").replacingOccurrences(of: ".", with: "") + ", " + day(date) }
    /// 28.12. for tight places such as widgets and calendars, where the year is clear.
    static func short(_ date: Date) -> String { string(date, "dd.MM.") }
    /// Today, 14:05. Yesterday, 14:05. After that the date.
    static func recent(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return partSay("Today", "Heute") + ", " + time(date) }
        if calendar.isDateInYesterday(date) { return partSay("Yesterday", "Gestern") + ", " + time(date) }
        return dayAndTime(date)
    }
    /// From "2026-12-28", as release notes and servers write it.
    static func from(_ text: String) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
    /// From "2026-12-28 17:59", as it is in Switzerland then. Nil without a time.
    static func moment(_ text: String) -> Date? {
        guard text.range(of: #"^\d{4}-\d{2}-\d{2}[ T]([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil else { return nil }
        let parts = text.split { "- T:".contains($0) }.compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4]))
    }

    /// What the system settings say, under Language & Region. Read each time, so a change counts at once.
    static var uses12Hours: Bool { twelve(Locale.autoupdatingCurrent) }
    static func twelve(_ locale: Locale) -> Bool { DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") ?? false }

    /// A calendar and a language of its own: a Buddhist or Japanese calendar, or a region with other digits, can't change the format.
    static func string(_ date: Date, _ format: String, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: AppScreenWords.language + "_CH@numbers=latn")
        f.timeZone = zone
        f.dateFormat = format
        if format.contains("a") { f.amSymbol = "AM"; f.pmSymbol = "PM" }
        return f.string(from: date)
    }
}
