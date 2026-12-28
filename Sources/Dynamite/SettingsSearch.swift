import IslandCore
import SwiftUI

// Property-wrapper spelling avoids the newer SDK's optional State macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

/// What's typed into the search field and what it found.
final class SettingsSearch: ObservableObject {
    let target = SettingsTarget()
    /// Made anew for each search: what's there depends on the Mac and the settings.
    var entries: () -> [SettingsEntry] = { [] }
    @Published var text = "" { didSet { if text != oldValue { hits = SettingsHit.find(text, in: entries()); chosen = hits.first?.id } } }
    @Published private(set) var hits: [SettingsHit] = []
    /// The one the arrow keys are at, or that was last opened.
    @Published private(set) var chosen: String?
    /// Raised to put the cursor into the field.
    @Published private(set) var focusRequest = 0
    var isOn: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

    func focus() { focusRequest += 1 }
    func move(_ step: Int) {
        guard !hits.isEmpty else { return }
        let at = hits.firstIndex { $0.id == chosen } ?? (step > 0 ? -1 : hits.count)
        chosen = hits[min(max(at + step, 0), hits.count - 1)].id
    }
    func openChosen() { if let hit = hits.first(where: { $0.id == chosen }) ?? hits.first { open(hit.entry) } }
    func open(_ entry: SettingsEntry) {
        chosen = entry.id
        target.aim(at: entry)
    }
}

/// Where a search result leads. Apart from the search, so the page stays still while you type.
final class SettingsTarget: ObservableObject {
    struct Aim: Equatable { let entry: SettingsEntry, turn: Int }
    @Published private(set) var aim: Aim?
    /// The row that's shining right now.
    @Published fileprivate(set) var lit: String?
    private var done = 0

    func aim(at entry: SettingsEntry) {
        aim = Aim(entry: entry, turn: (aim?.turn ?? 0) + 1)
        UserDefaults.standard.set(entry.page.rawValue, forKey: "settings.page")
    }

    /// The page is there: to the row, and let it shine once.
    @MainActor fileprivate func land(on proxy: ScrollViewProxy, page: SettingsPage, calm: Bool, reveal: (SettingsEntry) -> Void) async {
        guard let aim, aim.turn != done, aim.entry.page == page else { return }
        done = aim.turn
        lit = nil
        reveal(aim.entry)
        guard let spot = aim.entry.spot else { return }
        do {
            // Unfolded rows and a new page need a moment before they can be scrolled to.
            try await Task.sleep(for: .milliseconds(120))
            withAnimation(calm ? nil : .smooth(duration: 0.35)) { proxy.scrollTo(spot, anchor: .center) }
            try await Task.sleep(for: .milliseconds(calm ? 50 : 300))
            withAnimation(.easeOut(duration: 0.25)) { lit = spot }
            try await Task.sleep(for: .milliseconds(1300))
        } catch { return }
        withAnimation(.easeInOut(duration: 0.8)) { lit = nil }
    }
}

/// Goes around the pages and brings a search result into view.
struct SettingsLanding: ViewModifier {
    @ObservedObject var target: SettingsTarget
    let page: SettingsPage
    let reveal: (SettingsEntry) -> Void
    @Environment(\.accessibilityReduceMotion) private var calm

    private struct Trigger: Equatable { let aim: SettingsTarget.Aim?, page: SettingsPage }
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.environment(\.litSetting, target.lit)
                .task(id: Trigger(aim: target.aim, page: page)) { await target.land(on: proxy, page: page, calm: calm, reveal: reveal) }
        }
    }
}

private struct LitSettingKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    fileprivate(set) var litSetting: String? {
        get { self[LitSettingKey.self] }
        set { self[LitSettingKey.self] = newValue }
    }
}

extension View {
    /// A row the search can lead to, by the name it has in `SettingsEntry.all`.
    /// `reach`: how far the light goes past the row's content.
    func spot(_ name: String, reach: CGFloat = 6) -> some View { modifier(SettingsSpot(name: name, reach: reach)).id(name) }
}

private struct SettingsSpot: ViewModifier {
    let name: String
    let reach: CGFloat
    @Environment(\.litSetting) private var lit
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.14))
                .padding(-reach).opacity(lit == name ? 1 : 0).allowsHitTesting(false)
        }
    }
}

/// Above the list of pages. The arrow keys go through what was found, Return opens it, Esc empties the field.
struct SettingsSearchField: View {
    @ObservedObject var search: SettingsSearch
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            TextField("Search", text: $search.text).textFieldStyle(.plain).font(.system(size: 13)).focused($focused).autocorrectionDisabled()
                .onKeyPress(.downArrow) { search.move(1); return .handled }
                .onKeyPress(.upArrow) { search.move(-1); return .handled }
                .onSubmit { search.openChosen(); focused = true }
                .onExitCommand { if search.text.isEmpty { focused = false } else { search.text = "" } }
                .accessibilityLabel("Search settings")
            if !search.text.isEmpty {
                Button { search.text = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9).frame(height: 30)
        .background(.primary.opacity(focused ? 0.1 : 0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: search.focusRequest) { DispatchQueue.main.async { focused = true } }
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// In place of the pages while something is typed.
struct SettingsHits: View {
    @ObservedObject var search: SettingsSearch
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(search.hits) { hit in
                Button { search.open(hit.entry) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Image(systemName: hit.entry.page.symbol).font(.system(size: 12.5)).foregroundStyle(.secondary).frame(width: 20)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(hit.entry.title).font(.system(size: 13)).lineLimit(2)
                            if !hit.entry.place.isEmpty { Text(hit.entry.place).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(.primary.opacity(search.chosen == hit.id ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityAddTraits(search.chosen == hit.id ? .isSelected : [])
                .id(hit.id)
            }
            if search.hits.isEmpty {
                Text("Nothing found.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 8)
            }
        }
    }
}
