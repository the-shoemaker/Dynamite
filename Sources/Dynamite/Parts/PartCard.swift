import SwiftUI

// Settings pages, cards and rows. Part of AppParts: change it there, never inside an app.
//
//     PartPage("General") {
//         PartCard("Start", note: "Opens quietly in the menu bar.") {
//             Toggle("Open at Login", isOn: $opens)                        // Apple's own controls take on the look by themselves
//             Toggle(isOn: $sound) { Text("Sounds"); Text("When something is picked") }   // a second text is the small line below
//             LabeledContent("Folder") { Button("Choose…") { choose() } }
//             PartPicker("Theme", selection: $theme) { ForEach(Theme.allCases) { Text($0.title).tag($0) } }
//             PartSlider("Size", value: $size, in: 10...40, step: 1) { "\(Int($0)) pt" }
//             PartLink("Shortcuts", page: "general/shortcuts")
//             PartAction("Library", "Reload") { reload() }                 // a row that does something
//         }
//     }

// MARK: - Card

/// Rows on a card with fine lines between them. The title stands above it, a note below.
struct PartCard<Rows: View>: View {
    private let title: String?, note: String?, icons: Bool, rows: Rows
    /// Symbols grow with the text on an iPhone, and the lines move along.
    @ScaledMetric(relativeTo: .body) private var icon = PartStyle.icon

    /// `icons`: the rows start with a symbol, so the lines start at the text. Either every row of a card has one or none.
    init(_ title: LocalizedStringResource? = nil, note: LocalizedStringResource? = nil, icons: Bool = false, @ViewBuilder rows: () -> Rows) {
        self.title = title?.text; self.note = note?.text; self.icons = icons; self.rows = rows()
    }
    /// For texts that are translated already. Generic like Apple's own, or the compiler takes it for "Text" in quotes too and nothing is translated.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S?, note: S? = nil, icons: Bool = false, @ViewBuilder rows: () -> Rows) {
        self.title = title.map { String($0) }; self.note = note.map { String($0) }; self.icons = icons; self.rows = rows()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.headline).padding(.horizontal, PartStyle.inset).accessibilityAddTraits(.isHeader) }
            PartEach(rows) { row, isFirst in
                VStack(spacing: 0) {
                    if !isFirst { Divider().padding(.leading, PartStyle.inset + (icons ? icon + 12 : 0)).padding(.trailing, PartStyle.inset) }
                    row.padding(.horizontal, PartStyle.inset).padding(.vertical, 7)
                        .frame(maxWidth: .infinity, minHeight: PartStyle.rowHeight, alignment: .leading)
                }
            }
            .toggleStyle(PartToggleStyle()).labeledContentStyle(PartContentStyle()).labelStyle(PartLabelStyle())
            .partCard()
            if let note { Text(note).font(.partSmall).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, PartStyle.inset) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Font {
    /// The small line below a row and the note below a card.
    static var partSmall: Font {
        #if os(macOS)
        .system(size: 11.5)
        #else
        .footnote
        #endif
    }
}

/// Every row of a view builder on its own. macOS 14 has no public way to do this yet.
private struct PartEach<Rows: View, Row: View>: View {
    let rows: Rows, row: (AnyView, Bool) -> Row
    init(_ rows: Rows, @ViewBuilder row: @escaping (AnyView, Bool) -> Row) { self.rows = rows; self.row = row }

    var body: some View {
        if #available(macOS 15, iOS 18, *) {
            VStack(spacing: 0) { Group(subviews: rows) { all in ForEach(all) { row(AnyView($0), $0.id == all.first?.id) } } }
        } else {
            #if os(macOS)
            _VariadicView.Tree(Older(row: row)) { rows }
            #endif
        }
    }
    #if os(macOS)
    private struct Older: _VariadicView_MultiViewRoot {
        let row: (AnyView, Bool) -> Row
        func body(children: _VariadicView.Children) -> some View {
            VStack(spacing: 0) { ForEach(children) { row(AnyView($0), $0.id == children.first?.id) } }
        }
    }
    #endif
}

// MARK: - Rows

/// The text of a row: the first one is its name, a second one the small line below.
struct PartRowText<Label: View>: View {
    @ViewBuilder var label: Label
    var body: some View {
        PartEachText(label).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
}
private struct PartEachText<Label: View>: View {
    let label: Label
    init(_ label: Label) { self.label = label }
    var body: some View {
        if #available(macOS 15, iOS 18, *) {
            VStack(alignment: .leading, spacing: 2) { Group(subviews: label) { all in ForEach(all) { styled(AnyView($0), $0.id == all.first?.id) } } }
        } else {
            #if os(macOS)
            _VariadicView.Tree(Older()) { label }
            #endif
        }
    }
    #if os(macOS)
    private struct Older: _VariadicView_MultiViewRoot {
        func body(children: _VariadicView.Children) -> some View {
            VStack(alignment: .leading, spacing: 2) { ForEach(children) { styled(AnyView($0), $0.id == children.first?.id) } }
        }
    }
    #endif
}
@ViewBuilder private func styled(_ text: AnyView, _ isFirst: Bool) -> some View {
    if isFirst { text } else { text.font(.partSmall).foregroundStyle(.secondary) }
}

/// A row's name on the left and what belongs to it on the right. If both don't fit, the name wraps first, but keeps room for a whole word.
/// Only then does the right side get narrower. An HStack would squeeze a button to "S…" or break the name inside a word.
/// If the right side can't get narrower, or doesn't want to (`PartGoesBelow`), it goes below the name. A menu does.
struct PartRow: Layout {
    private let gap: CGFloat = 12, leastName: CGFloat = 120
    private func widths(_ subviews: Subviews, in width: CGFloat?) -> (name: CGFloat, end: CGFloat, isBelow: Bool) {
        let name = subviews[0].sizeThatFits(.unspecified).width, end = subviews[1].sizeThatFits(.unspecified).width
        guard let width, width.isFinite else { return (name, end, false) }
        let room = max(width - gap - min(name, leastName), 0)
        if end > room, subviews[1][PartGoesBelow.self] { return (width, min(end, width), true) }
        let real = end <= room ? end : subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil)).width
        if real > room + 1 { return (width, min(real, width), true) }
        return (max(width - gap - real, 0), real, false)
    }
    private func heights(_ subviews: Subviews, _ w: (name: CGFloat, end: CGFloat, isBelow: Bool)) -> (name: CGFloat, end: CGFloat) {
        (subviews[0].sizeThatFits(ProposedViewSize(width: w.name, height: nil)).height, subviews[1].sizeThatFits(ProposedViewSize(width: w.end, height: nil)).height)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let w = widths(subviews, in: proposal.width), h = heights(subviews, w)
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? w.name + gap + w.end, height: w.isBelow ? h.name + 6 + h.end : max(h.name, h.end))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let w = widths(subviews, in: bounds.width), name = ProposedViewSize(width: w.name, height: nil), end = ProposedViewSize(width: w.end, height: nil)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: w.isBelow ? bounds.minY : bounds.midY), anchor: w.isBelow ? .topLeading : .leading, proposal: name)
        subviews[1].place(at: w.isBelow ? CGPoint(x: bounds.minX, y: bounds.maxY) : CGPoint(x: bounds.maxX, y: bounds.midY), anchor: w.isBelow ? .bottomLeading : .trailing, proposal: end)
    }
}

private struct PartGoesBelow: LayoutValueKey { static let defaultValue = false }

private struct PartSwitchKey: EnvironmentKey { static let defaultValue: Color? = nil }
extension EnvironmentValues {
    fileprivate var partSwitch: Color? { get { self[PartSwitchKey.self] } set { self[PartSwitchKey.self] = newValue } }
}
extension View {
    /// The colour of all switches in here that are on, for an app whose own colour doesn't suit them, for example white or grey. Goes on the settings as a whole.
    func partSwitches(_ colour: Color?) -> some View { environment(\.partSwitch, colour) }
}

struct PartToggleStyle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View { PartToggleRow(row: c) }
}
private struct PartToggleRow: View {
    let row: ToggleStyleConfiguration
    @Environment(\.partSwitch) private var colour
    var body: some View {
        PartRow {
            PartRowText { row.label }.accessibilityHidden(true)
            if let colour { control.tint(colour) } else { control }
        }
    }
    // The switch keeps the label for VoiceOver.
    private var control: some View {
        Toggle(isOn: row.$isOn) { row.label }.labelsHidden().toggleStyle(.switch)
        #if os(macOS)
            .controlSize(.small)
        #endif
    }
}

struct PartContentStyle: LabeledContentStyle {
    func makeBody(configuration c: Configuration) -> some View { PartContentRow(row: c) }
}
private struct PartContentRow: View {
    let row: LabeledContentStyleConfiguration
    @Namespace private var pair
    @Environment(\.dynamicTypeSize) private var typeSize
    // Never combined into one: VoiceOver could then no longer type in a field, and a second button wouldn't exist for it.
    private var name: some View { PartRowText { row.label }.accessibilityElement(children: .combine).accessibilityLabeledPair(role: .label, id: 0, in: pair) }
    private var end: some View {
        HStack(spacing: 8) { row.content }
        #if os(iOS)
            .buttonStyle(PartTextButtonStyle())
        #endif
            .foregroundStyle(.secondary).accessibilityLabeledPair(role: .content, id: 0, in: pair)
    }
    var body: some View {
        // Side by side, very large text would break inside its words.
        if typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: 4) { name; end } }
        else { PartRow { name; end.multilineTextAlignment(.trailing) } }
    }
}

#if os(iOS)
/// A button at the end of a row on an iPhone. Without this it takes on the grey of a value and doesn't look like a button.
struct PartTextButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundStyle(!isEnabled ? AnyShapeStyle(.tertiary) : c.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
            .opacity(c.isPressed ? 0.4 : 1).frame(minHeight: 32).contentShape(.rect)
    }
}
#endif

/// Symbols of all rows in one column, however wide each one is.
struct PartLabelStyle: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View {
        HStack(spacing: 12) { PartSymbol { c.icon }; c.title }
    }
}
/// The symbol in front of a row, always in a column of the same width.
struct PartSymbol<Icon: View>: View {
    @ViewBuilder var icon: Icon
    @ScaledMetric(relativeTo: .body) private var width = PartStyle.icon
    #if os(macOS)
    private let font = Font.system(size: 15)
    #else
    private let font = Font.body
    #endif
    init(@ViewBuilder icon: () -> Icon) { self.icon = icon() }
    var body: some View { icon.font(font).frame(width: width).accessibilityHidden(true) }
}

/// A choice as a menu. With `segmented`, all options side by side where there is room for them, otherwise the menu as well.
struct PartPicker<Value: Hashable, Options: View>: View {
    private let title: String, note: String?, segmented: Bool, selection: Binding<Value>, options: Options
    init(_ title: LocalizedStringResource, note: LocalizedStringResource? = nil, segmented: Bool = false, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title.text; self.note = note?.text; self.segmented = segmented; self.selection = selection; self.options = options()
    }
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, note: S? = nil, segmented: Bool = false, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = String(title); self.note = note.map { String($0) }; self.segmented = segmented; self.selection = selection; self.options = options()
    }
    var body: some View {
        PartRow {
            PartRowText { Text(title); if let note { Text(note) } }.accessibilityHidden(true)
            if segmented { ViewThatFits(in: .horizontal) { picker.pickerStyle(.segmented).fixedSize(); menu.fixedSize() } } else { menu.layoutValue(key: PartGoesBelow.self, value: true) }
        }
    }
    private var menu: some View {
        #if os(iOS)
        // The system would break a long choice in very large text into lines and cut them off. So it gets smaller until it fits.
        ViewThatFits(in: .horizontal) {
            let menu = picker.pickerStyle(.menu)
            menu.fixedSize()
            menu.fixedSize().dynamicTypeSize(...(.accessibility3))
            menu.fixedSize().dynamicTypeSize(...(.accessibility1))
            menu.fixedSize().dynamicTypeSize(...(.xxLarge))
            menu.fixedSize().dynamicTypeSize(...(.large))
            menu.dynamicTypeSize(...(.large))
        }
        // Without the menu's own margin, its text ends where the switches and values above and below do, and starts where the name does when it's below it.
        .padding(.horizontal, -12)
        #else
        picker.pickerStyle(.menu)
        #endif
    }
    private var picker: some View {
        Picker(title, selection: selection) { options }.labelsHidden()
        #if os(iOS)
            .tint(.secondary)
        #endif
    }
}

/// A slider with its value beside it. `text` says the value in words anybody understands.
struct PartSlider: View {
    private let title: String, note: String?, value: Binding<Double>, range: ClosedRange<Double>, step: Double?, text: (Double) -> String
    init(_ title: LocalizedStringResource, note: LocalizedStringResource? = nil, value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil, text: @escaping (Double) -> String) {
        self.title = title.text; self.note = note?.text; self.value = value; self.range = range; self.step = step; self.text = text
    }
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, note: S? = nil, value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil, text: @escaping (Double) -> String) {
        self.title = String(title); self.note = note.map { String($0) }; self.value = value; self.range = range; self.step = step; self.text = text
    }
    /// Rounded here and not by the slider, which would draw a mark for every step.
    private var rounded: Binding<Double> {
        guard let step else { return value }
        return Binding(get: { value.wrappedValue }, set: { new in
            let to = min(max((new / step).rounded() * step, range.lowerBound), range.upperBound)
            if to != value.wrappedValue { value.wrappedValue = to }
        })
    }
    private var label: some View { PartRowText { Text(title); if let note { Text(note) } } }
    private var number: some View { Text(text(value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary) }
    private var slider: some View { Slider(value: rounded, in: range) { Text(title) }.labelsHidden().accessibilityValue(text(value.wrappedValue)) }

    var body: some View {
        #if os(macOS)
        PartRow {
            label.accessibilityHidden(true)
            HStack(spacing: 12) {
                slider.controlSize(.small).frame(minWidth: 70, idealWidth: 170, maxWidth: 170)
                number.fixedSize().frame(minWidth: 52, alignment: .trailing).accessibilityHidden(true)
            }
        }
        #else
        VStack(spacing: 6) {
            HStack { label; Spacer(minLength: 12); number }.accessibilityHidden(true)
            slider
        }
        .padding(.vertical, 5)
        #endif
    }
}

/// A row that leads somewhere: to a page of the settings (›) or out of the app (↗). One that does something is `PartAction`.
struct PartLink: View {
    private enum Goal { case page(String), web(URL), action(() -> Void) }
    private let title: String, symbol: String?, value: String?, goal: Goal
    @EnvironmentObject private var nav: PartNav
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    private init(ready title: String, _ symbol: String?, _ value: String?, _ goal: Goal) { self.title = title; self.symbol = symbol; self.value = value; self.goal = goal }
    init(_ title: LocalizedStringResource, _ symbol: String? = nil, value: String? = nil, page: String) { self.init(ready: title.text, symbol, value, .page(page)) }
    init(_ title: LocalizedStringResource, _ symbol: String? = nil, url: URL) { self.init(ready: title.text, symbol, nil, .web(url)) }
    @available(*, deprecated, message: "Nobody sees on a Mac that this row can be clicked. Use PartAction(\"Name\", \"Verb\") { … }")
    init(_ title: LocalizedStringResource, _ symbol: String? = nil, action: @escaping () -> Void) { self.init(ready: title.text, symbol, nil, .action(action)) }
    @_disfavoredOverload init<S: StringProtocol>(_ title: S, _ symbol: String? = nil, value: String? = nil, page: String) { self.init(ready: String(title), symbol, value, .page(page)) }
    @_disfavoredOverload init<S: StringProtocol>(_ title: S, _ symbol: String? = nil, url: URL) { self.init(ready: String(title), symbol, nil, .web(url)) }
    @available(*, deprecated, message: "Nobody sees on a Mac that this row can be clicked. Use PartAction(\"Name\", \"Verb\") { … }")
    @_disfavoredOverload init<S: StringProtocol>(_ title: S, _ symbol: String? = nil, action: @escaping () -> Void) { self.init(ready: String(title), symbol, nil, .action(action)) }

    var body: some View {
        Button {
            switch goal {
            case .page(let page): nav.open(page)
            case .web(let url): openURL(url)
            case .action(let action): action()
            }
        } label: {
            HStack(spacing: 12) {
                if let symbol { Label { name } icon: { Image(systemName: symbol) } } else { name }
                Spacer(minLength: 0)
                if let value, !typeSize.isAccessibilitySize { Text(value).foregroundStyle(.secondary) }
                switch goal {
                case .page: end("chevron.right")
                case .web: end("arrow.up.right")
                case .action: EmptyView()
                }
            }
        }
        .buttonStyle(PartRowButtonStyle())
        .accessibilityAddTraits({ if case .web = goal { .isLink } else { [] } }())
    }
    /// With very large text the value goes below the name.
    @ViewBuilder private var name: some View {
        if let value, typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: 2) { Text(title); Text(value).foregroundStyle(.secondary) }.multilineTextAlignment(.leading) }
        else { Text(title) }
    }
    private func end(_ symbol: String) -> some View { Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
}

/// A row that does something. On the Mac it has a button at its end with one word, "Show" or "Remove…" (… only if something is asked first).
/// On iPhone and iPad the whole row is the button, in the app's colour, or red if it destroys something.
struct PartAction: View {
    private let title: String, verb: String, note: String?, symbol: String?, destroys: Bool, action: () -> Void
    /// `note` is the small line below the name.
    init(_ title: LocalizedStringResource, _ verb: LocalizedStringResource, note: LocalizedStringResource? = nil, symbol: String? = nil, destroys: Bool = false, action: @escaping () -> Void) {
        self.init(ready: title.text, verb.text, note?.text, symbol, destroys, action)
    }
    @_disfavoredOverload init<S: StringProtocol>(_ title: S, _ verb: S, note: S? = nil, symbol: String? = nil, destroys: Bool = false, action: @escaping () -> Void) {
        self.init(ready: String(title), String(verb), note.map { String($0) }, symbol, destroys, action)
    }
    private init(ready title: String, _ verb: String, _ note: String?, _ symbol: String?, _ destroys: Bool, _ action: @escaping () -> Void) {
        self.title = title; self.verb = verb; self.note = note; self.symbol = symbol; self.destroys = destroys; self.action = action
    }
    var body: some View {
        #if os(macOS)
        LabeledContent { Button(verb, role: destroys ? .destructive : nil, action: action).accessibilityLabel(verb + ", " + title) } label: {
            if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
            if let note { Text(note) }
        }
        #else
        Button(role: destroys ? .destructive : nil, action: action) {
            HStack(spacing: 0) {
                PartRowText {
                    Group { if let symbol { Label(title, systemImage: symbol) } else { Text(title) } }.foregroundStyle(destroys ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                    if let note { Text(note) }
                }
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(PartRowButtonStyle())
        #endif
    }
}

/// "Show Welcome Again", the same in every app: a card of its own near the end of General. The search finds it as "welcome".
struct PartWelcomeAgain: View {
    let show: () -> Void
    init(_ show: @escaping () -> Void) { self.show = show }
    var body: some View {
        PartCard { PartAction(partSay("Show Welcome Again", "Willkommen nochmals zeigen"), partSay("Show", "Zeigen"), action: show).partSpot("welcome") }
    }
}

/// The whole row can be pressed, up to the edges of the card.
struct PartRowButtonStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: PartStyle.rowHeight - 14, alignment: .leading)
            .padding(.horizontal, PartStyle.inset).padding(.vertical, 7)
            .background(Color.primary.opacity(c.isPressed ? 0.07 : 0)).contentShape(.rect)
            .padding(.horizontal, -PartStyle.inset).padding(.vertical, -7)
    }
}
