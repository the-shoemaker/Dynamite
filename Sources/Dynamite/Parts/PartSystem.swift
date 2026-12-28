import SwiftUI
#if os(macOS)
import ServiceManagement
#endif

// What the system has a say in: permissions, opening at login, keyboard shortcuts. The same rows in every app.
// Part of AppParts: change it there, never inside an app.
//
//     PartPage("Permissions") { PartPermissions(screens.about.permissions) }      // the ones the welcome screen asks for, nothing written twice
//     PartCard("Start") { PartLogin() }                                           // Mac
//     LabeledContent("Server") { PartStatus("Connected", .good) }
//     LabeledContent("Pick Color") { PartShortcut(shortcut?.text, isRecording: …, record: …, stop: …, remove: …) }     // Mac

/// How something stands: a symbol and a word, never only a colour.
struct PartStatus: View {
    enum Kind { case good, off, problem, busy }
    private let text: String, kind: Kind
    init(_ text: LocalizedStringResource, _ kind: Kind) { self.text = text.text; self.kind = kind }
    @_disfavoredOverload init<S: StringProtocol>(_ text: S, _ kind: Kind) { self.text = String(text); self.kind = kind }

    var body: some View {
        HStack(spacing: 5) {
            switch kind {
            case .good: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
            case .off: Image(systemName: "minus.circle").foregroundStyle(.secondary).accessibilityHidden(true)
            case .problem: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            case .busy: ProgressView().controlSize(.small)
            }
            Text(text).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Permissions

/// All permissions of an app on one card. Each row says what it is for and how it stands, and follows a change in the system settings by itself.
/// The search finds a row as "permission " and its id, for example "permission accessibility".
struct PartPermissions: View {
    private let title: String?, note: String?, restart: Bool
    @StateObject private var list: AppPermissionList

    /// `restart`: Mac, for permissions such as screen recording that sometimes only work after the app was opened again.
    /// `arguments`: what it is opened with then. An app without a Dock icon needs this to show its settings again, or it seems to be gone.
    init(_ title: LocalizedStringResource? = nil, note: LocalizedStringResource? = nil, restart: Bool = false, arguments: [String] = [], _ all: [AppPermission]) {
        self.title = title?.text; self.note = note?.text; self.restart = restart
        _list = StateObject(wrappedValue: AppPermissionList(all, arguments: arguments))
    }

    var body: some View {
        PartCard(title, note: note, icons: true) {
            ForEach(list.all) { PartPermissionRow(list: list, permission: $0).partSpot("permission " + $0.id) }
        }
        .task(id: list.visits) { await list.followForAWhile() }
        .onReceive(NotificationCenter.default.publisher(for: Self.cameBack)) { _ in Task { await list.refresh() } }
        #if os(macOS)
        if restart {
            PartCard {
                LabeledContent { Button(AppScreenWords.current.restart) { list.restart() } } label: {
                    Text(partSay("Just allowed something?", "Gerade etwas erlaubt?"))
                    Text(partSay("Sometimes it only works after a restart.", "Manchmal gilt es erst nach einem Neustart."))
                }
                .partSpot("restart")
            }
        }
        #endif
    }
    #if os(macOS)
    private static let cameBack = NSApplication.didBecomeActiveNotification
    #else
    private static let cameBack = UIApplication.didBecomeActiveNotification
    #endif
}

private struct PartPermissionRow: View {
    @ObservedObject var list: AppPermissionList
    let permission: AppPermission
    @Environment(\.dynamicTypeSize) private var typeSize

    private var end: some View { AppPermissionEnd(list: list, permission: permission, isShort: true) }
    private var reason: some View { Text(permission.reason).font(.partSmall).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }

    var body: some View {
        #if os(macOS)
        PartRow {
            HStack(spacing: 12) {
                PartSymbol { Image(systemName: permission.symbol) }
                PartRowText { AppPermissionName(permission: permission); Text(permission.reason) }
            }
            .accessibilityElement(children: .combine)
            end
        }
        #else
        // On an iPhone, the reason gets the whole width. Beside a button it would be a narrow strip.
        HStack(spacing: 12) {
            PartSymbol { Image(systemName: permission.symbol) }
            VStack(alignment: .leading, spacing: 2) {
                if typeSize.isAccessibilitySize { AppPermissionName(permission: permission); reason; end.padding(.top, 4) }
                else { PartRow { AppPermissionName(permission: permission); end }; reason }
            }
        }
        .padding(.vertical, 4)
        #endif
    }
}

#if os(macOS)

// MARK: - Opening at login

/// The switch "Open at Login". The system keeps the answer, so it is asked every time instead of remembered.
struct PartLogin: View {
    private let note: String?
    @StateObject private var item = PartLoginItem()
    init(note: LocalizedStringResource? = nil) { self.note = note?.text }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding { item.isOn } set: { item.set($0) }) {
                Text(partSay("Open at Login", "Beim Anmelden öffnen"))
                if let line = item.problem ?? (item.needsApproval ? partSay("Still off under System Settings › General › Login Items.", "Noch ausgeschaltet unter Systemeinstellungen › Allgemein › Anmeldeobjekte.") : note) { Text(line) }
            }
            if item.needsApproval { Button(AppScreenWords.current.settings) { SMAppService.openSystemSettingsLoginItems() } }
        }
        .partSpot("login")
        .onAppear { item.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in item.refresh() }
    }
}

// MARK: - Shortcuts

/// The field for a keyboard shortcut. Only the look: listening to the keys and registering the shortcut stays with the app.
struct PartShortcut: View {
    private let keys: String?, held: String, isRecording: Bool, isTaken: Bool, record: () -> Void, stop: () -> Void, remove: () -> Void
    /// Many apps end the recording as soon as the mouse goes down anywhere. By the time it comes up, the × would mean "remove"
    /// and the field "record": the click that cancels must do nothing more.
    @StateObject private var click = Click()
    private final class Click: ObservableObject {
        var ended = Date.distantPast
        var isTheSame: Bool { Date().timeIntervalSince(ended) < 0.6 }
    }
    /// `keys`: such as "⌃⌥C", nil without one. `held`: the modifier keys pressed down while recording. `isTaken`: another app or macOS already has it.
    init(_ keys: String?, held: String = "", isRecording: Bool, isTaken: Bool = false, record: @escaping () -> Void, stop: @escaping () -> Void, remove: @escaping () -> Void) {
        self.keys = keys; self.held = held; self.isRecording = isRecording; self.isTaken = isTaken; self.record = record; self.stop = stop; self.remove = remove
    }
    private var text: String { isRecording ? held.isEmpty ? partSay("Press Keys", "Tasten drücken") : held + " …" : keys ?? partSay("Record…", "Aufnehmen …") }

    var body: some View {
        HStack(spacing: 6) {
            if isTaken, !isRecording, keys != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(taken).accessibilityLabel(taken) }
            Button { if isRecording { stop() } else if !click.isTheSame { record() } } label: {
                Text(text).foregroundStyle(isRecording || keys == nil ? .secondary : .primary).lineLimit(1).fixedSize()
                    .padding(.leading, 10).padding(.trailing, hasEnd ? 26 : 10).frame(minWidth: 84, minHeight: 24)
                    .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(isRecording ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(PartStyle.outline))) }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) {
                if hasEnd {
                    Button { if isRecording { stop() } else if !click.isTheSame { remove() } } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.tertiary).frame(width: 24, height: 24).contentShape(.rect) }
                        .buttonStyle(.plain).help(end).accessibilityLabel(end)
                }
            }
        }
        .onChange(of: isRecording) { _, now in if !now { click.ended = Date() } }
        .onDisappear { if isRecording { stop() } }
    }
    private var hasEnd: Bool { isRecording || keys != nil }
    private var end: String { isRecording ? partSay("Cancel", "Abbrechen") : partSay("Remove Shortcut", "Kurzbefehl entfernen") }
    private var taken: String { partSay("Used by macOS or another app", "Von macOS oder einer anderen App belegt") }
}

@MainActor
private final class PartLoginItem: ObservableObject {
    @Published private(set) var isOn = false
    @Published private(set) var needsApproval = false
    @Published private(set) var problem: String?
    func refresh() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }
    func set(_ on: Bool) {
        problem = nil
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { problem = partSay("macOS didn’t allow the change.", "macOS hat die Änderung nicht erlaubt.") }
        refresh()
        if needsApproval { problem = nil }
    }
}
#endif
