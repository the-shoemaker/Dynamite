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
//         }
//     }

// MARK: - Card

/// Rows on a card with fine lines between them. The title stands above it, a note below.
struct PartCard<Rows: View>: View {
    private let title: String?, note: String?, icons: Bool, rows: Rows

    /// `icons`: the rows start with a symbol, so the lines start at the text. Either every row of a card has one or none.
    init(_ title: LocalizedStringResource? = nil, note: LocalizedStringResource? = nil, icons: Bool = false, @ViewBuilder rows: () -> Rows) {
        self.title = title?.text; self.note = note?.text; self.icons = icons; self.rows = rows()
    }
    @_disfavoredOverload
    init(_ title: String?, note: String? = nil, icons: Bool = false, @ViewBuilder rows: () -> Rows) {
        self.title = title; self.note = note; self.icons = icons; self.rows = rows()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.headline).padding(.horizontal, PartStyle.inset).accessibilityAddTraits(.isHeader) }
            PartEach(rows) { row, isFirst in
                VStack(spacing: 0) {
                    if !isFirst { Divider().padding(.leading, PartStyle.inset + (icons ? PartStyle.icon + 12 : 0)).padding(.trailing, PartStyle.inset) }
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
struct PartRow: Layout {
    private let gap: CGFloat = 12, leastName: CGFloat = 120
    private func widths(_ subviews: Subviews, in width: CGFloat?) -> (name: CGFloat, end: CGFloat) {
        let name = subviews[0].sizeThatFits(.unspecified).width, end = subviews[1].sizeThatFits(.unspecified).width
        guard let width, width.isFinite else { return (name, end) }
        let room = max(width - gap - min(name, leastName), 0)
        let real = min(end <= room ? end : subviews[1].sizeThatFits(ProposedViewSize(width: room, height: nil)).width, width)
        return (max(width - gap - real, 0), real)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let w = widths(subviews, in: proposal.width)
        let heights = [w.name, w.end].enumerated().map { subviews[$0.offset].sizeThatFits(ProposedViewSize(width: $0.element, height: nil)).height }
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? w.name + gap + w.end, height: heights.max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let w = widths(subviews, in: bounds.width)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: w.name, height: nil))
        subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(width: w.end, height: nil))
    }
}

struct PartToggleStyle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        PartRow {
            PartRowText { c.label }.accessibilityHidden(true)
            // The switch keeps the label for VoiceOver.
            Toggle(isOn: c.$isOn) { c.label }.labelsHidden().toggleStyle(.switch)
            #if os(macOS)
                .controlSize(.small)
            #endif
        }
    }
}

struct PartContentStyle: LabeledContentStyle {
    func makeBody(configuration c: Configuration) -> some View {
        PartRow {
            PartRowText { c.label }
            HStack(spacing: 8) { c.content }.foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Symbols of all rows in one column, however wide each one is.
struct PartLabelStyle: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View {
        HStack(spacing: 12) { c.icon.font(PartIcon.font).frame(width: PartStyle.icon).accessibilityHidden(true); c.title }
    }
}
private enum PartIcon {
    #if os(macOS)
    static let font = Font.system(size: 15)
    #else
    static let font = Font.body
    #endif
}

/// A choice as a menu. With `segmented`, all options side by side where there is room for them, otherwise the menu as well.
struct PartPicker<Value: Hashable, Options: View>: View {
    private let title: String, note: String?, segmented: Bool, selection: Binding<Value>, options: Options
    init(_ title: LocalizedStringResource, note: LocalizedStringResource? = nil, segmented: Bool = false, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title.text; self.note = note?.text; self.segmented = segmented; self.selection = selection; self.options = options()
    }
    @_disfavoredOverload
    init(_ title: String, note: String? = nil, segmented: Bool = false, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title; self.note = note; self.segmented = segmented; self.selection = selection; self.options = options()
    }
    var body: some View {
        PartRow {
            PartRowText { Text(title); if let note { Text(note) } }.accessibilityHidden(true)
            if segmented { ViewThatFits(in: .horizontal) { picker.pickerStyle(.segmented); picker.pickerStyle(.menu) } } else { picker }
        }
    }
    private var picker: some View {
        Picker(title, selection: selection) { options }.labelsHidden().fixedSize()
        #if os(iOS)
            .tint(.secondary)
        #endif
    }
}

/// A slider with its value beside it. `text` says the value in words anybody understands.
struct PartSlider: View {
    private let title: String, note: String?, value: Binding<Double>, range: ClosedRange<Double>, step: Double?, text: (Double) -> String
    init(_ title: LocalizedStringResource, note: LocalizedStringResource? = nil, value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil, text: @escaping (Double) -> String) {
        self.init(title.text, note: note?.text, value: value, in: range, step: step, text: text)
    }
    @_disfavoredOverload
    init(_ title: String, note: String? = nil, value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil, text: @escaping (Double) -> String) {
        self.title = title; self.note = note; self.value = value; self.range = range; self.step = step; self.text = text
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

/// A row that leads somewhere: to a page of the settings (›), out of the app (↗), or does something.
struct PartLink: View {
    private enum Goal { case page(String), web(URL), action(() -> Void) }
    private let title: String, symbol: String?, value: String?, goal: Goal
    @EnvironmentObject private var nav: PartNav
    @Environment(\.openURL) private var openURL

    private init(ready title: String, _ symbol: String?, _ value: String?, _ goal: Goal) { self.title = title; self.symbol = symbol; self.value = value; self.goal = goal }
    init(_ title: LocalizedStringResource, _ symbol: String? = nil, value: String? = nil, page: String) { self.init(ready: title.text, symbol, value, .page(page)) }
    init(_ title: LocalizedStringResource, _ symbol: String? = nil, url: URL) { self.init(ready: title.text, symbol, nil, .web(url)) }
    init(_ title: LocalizedStringResource, _ symbol: String? = nil, action: @escaping () -> Void) { self.init(ready: title.text, symbol, nil, .action(action)) }
    @_disfavoredOverload init(_ title: String, _ symbol: String? = nil, value: String? = nil, page: String) { self.init(ready: title, symbol, value, .page(page)) }
    @_disfavoredOverload init(_ title: String, _ symbol: String? = nil, url: URL) { self.init(ready: title, symbol, nil, .web(url)) }
    @_disfavoredOverload init(_ title: String, _ symbol: String? = nil, action: @escaping () -> Void) { self.init(ready: title, symbol, nil, .action(action)) }

    var body: some View {
        Button {
            switch goal {
            case .page(let page): nav.open(page)
            case .web(let url): openURL(url)
            case .action(let action): action()
            }
        } label: {
            HStack(spacing: 12) {
                if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
                Spacer(minLength: 0)
                if let value { Text(value).foregroundStyle(.secondary) }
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
    private func end(_ symbol: String) -> some View { Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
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
