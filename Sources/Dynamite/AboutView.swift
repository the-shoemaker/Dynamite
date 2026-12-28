import IslandCore
import MacAppUpdates
import SwiftUI

// Property-wrapper spelling avoids the newer SDK's optional State macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

/// The icon, the version, updates, links, and what the newest versions brought.
struct AboutView: View {
    @ObservedObject var updater: NativeUpdater
    @ObservedObject var state: SettingsSidebarState
    @ViewState<[ReleaseNotes]> private var releases = []
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }

    var body: some View {
        Group {
            switch state.aboutPage {
            case nil: main
            case .privacy?: subpage("Privacy") { PrivacyText() }
            case .licenses?: subpage("Acknowledgements") { Licenses() }
            case .releases?: subpage("Release Notes") { ForEach(releases) { ReleaseCard(release: $0) } }
            }
        }
        .onAppear {
            guard releases.isEmpty, let folder = Bundle.main.resourceURL?.appendingPathComponent("ReleaseNotes") else { return }
            releases = ReleaseNotes.load(from: folder)
        }
        .onDisappear { state.aboutPage = nil }
    }

    private var main: some View {
        ScrollView {
            VStack(spacing: 30) {
                header
                VStack(spacing: 14) {
                    updates
                    links
                }
                if !releases.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("What’s New").font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
                            .spot("about/news")
                        // Only the newest two, so the page doesn't grow with every version.
                        ForEach(releases.prefix(2)) { ReleaseCard(release: $0) }
                        if releases.count > 2 {
                            Button { state.aboutPage = .releases } label: { row("All Release Notes", "clock.arrow.circlepath", "chevron.right") }
                                .buttonStyle(.plain).modifier(AboutCard())
                        }
                    }
                }
            }
            .modifier(AboutColumn())
            .background(alignment: .top) { glow }
        }
        .pageTop("About")
    }

    private func subpage(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView { VStack(spacing: 14) { PageTitle(title); content() }.modifier(AboutColumn()) }
            .pageTop(title)
            // Stays in reach while the page scrolls, and clear of the window buttons once the sidebar is closed.
            .overlay(alignment: .topLeading) {
                Button { state.aboutPage = nil } label: {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).keyboardShortcut("[").help("Back (⌘[)").accessibilityLabel("Back")
                .padding(.leading, state.isOpen ? 14 : 128).frame(height: 40).ignoresSafeArea(.container, edges: .top)
            }
    }

    private var header: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 116, height: 116)
                .shadow(color: .black.opacity(0.22), radius: 18, y: 9).padding(.bottom, 10).accessibilityHidden(true)
            Text("Dynamite").font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader).pageTopMarker()
            Text("Version \(version)").font(.system(size: 15, weight: .medium)).monospacedDigit().textSelection(.enabled).help("Build \(build)")
            if let release = releases.first(where: { $0.version == version }), let date = release.dateText {
                Text("Released \(date)").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var updates: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 15)).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Updates").font(.system(size: 14))
                    Text(!updater.status.isEmpty ? updater.status : updater.lastChecked.map { "Last checked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not checked yet")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button("Check Now") { updater.checkForUpdates() }.disabled(!updater.canCheck)
            }
            .padding(.horizontal, 14).frame(minHeight: 52).spot("about/updates", reach: 0)
            divider
            toggle("Check automatically", $updater.automaticallyChecks).disabled(!updater.isConfigured).spot("about/check", reach: 0)
            divider
            toggle("Download and install automatically", $updater.automaticallyInstalls)
                .disabled(!updater.isConfigured || !updater.automaticallyChecks).spot("about/install", reach: 0)
        }
        .modifier(AboutCard())
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.small)
            .padding(.leading, 50).padding(.trailing, 14).frame(minHeight: 42)
    }

    private var links: some View {
        VStack(spacing: 0) {
            Button { state.aboutPage = .privacy } label: { row("Privacy", "hand.raised", "chevron.right") }.spot("about/privacy", reach: 0)
            divider
            Button { state.aboutPage = .licenses } label: { row("Acknowledgements", "heart.text.square", "chevron.right") }.spot("about/licenses", reach: 0)
            divider
            link("Help and Feedback", "questionmark.bubble", "https://github.com/the-shoemaker/Dynamite/issues").spot("about/help", reach: 0)
            divider
            link("Website", "globe", "https://nsbmedia.ch/apps/dynamite").spot("about/website", reach: 0)
            divider
            link("Source Code", "chevron.left.forwardslash.chevron.right", "https://github.com/the-shoemaker/Dynamite").spot("about/source", reach: 0)
            divider
            Button { NSApp.terminate(nil) } label: { row("Quit Dynamite", "power", nil) }.spot("about/quit", reach: 0)
        }
        .buttonStyle(.plain)
        .modifier(AboutCard())
    }

    private var divider: some View { Divider().padding(.leading, 50) }
    private func link(_ title: String, _ symbol: String, _ address: String) -> some View {
        Link(destination: URL(string: address)!) { row(title, symbol, "arrow.up.right") }
    }
    private func row(_ title: String, _ symbol: String, _ end: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 24)
            Text(title).font(.system(size: 14))
            Spacer(minLength: 12)
            if let end { Image(systemName: end).font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary) }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14).frame(minHeight: 42).contentShape(Rectangle())
    }

    /// The icon's own colors, as light behind it.
    private var glow: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.98, green: 0.70, blue: 0.46).opacity(0.34), .clear],
                           center: .init(x: 0.42, y: 0.34), startRadius: 0, endRadius: 280)
            RadialGradient(colors: [Color(red: 0.86, green: 0.45, blue: 0.36).opacity(0.24), .clear],
                           center: .init(x: 0.62, y: 0.46), startRadius: 0, endRadius: 240)
        }
        .frame(height: 430)
        .mask { LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom) }
        .padding(.top, -110)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct AboutColumn: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth: 540).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 30).frame(maxWidth: .infinity)
    }
}

private struct AboutCard: ViewModifier {
    func body(content: Content) -> some View {
        content.background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.06)) }
    }
}

private struct ReleaseCard: View {
    let release: ReleaseNotes
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(release.headline ?? "Dynamite \(release.version)").font(.system(size: 16, weight: .semibold))
                    Spacer(minLength: 12)
                    Text(release.version).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 3).background(.primary.opacity(0.1), in: Capsule())
                }
                if let date = release.dateText { Text(date).font(.system(size: 12.5)).foregroundStyle(.secondary) }
            }
            ForEach(release.groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    if !group.title.isEmpty {
                        Label(group.title, systemImage: group.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    ForEach(group.points, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(.tertiary).frame(width: 4, height: 4).offset(y: -4)
                            Text(point).font(.system(size: 13.5)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .modifier(AboutCard())
    }
}

private extension ReleaseNotes {
    var dateText: String? {
        day.flatMap { Calendar(identifier: .gregorian).date(from: $0) }?.formatted(.dateTime.day().month(.wide).year())
    }
}
private extension ReleaseNotes.Group {
    var symbol: String {
        switch title {
        case "New": return "sparkles"
        case "Better": return "wand.and.rays"
        default: return "checkmark.circle"
        }
    }
}

private struct PrivacyText: View {
    private static let parts = [
        ("On this Mac", "Dynamite has no account, no analytics and no tracking. Your settings stay on this Mac, and so do the files of a performance test."),
        ("On the network", "While Internet offline or online is on, it pings 9.9.9.9 (Quad9), or the address you enter, to notice when the connection drops. It asks GitHub for new versions when you check, or by itself if you turn on Check automatically. Only then it also looks for notices on nsbmedia.ch when you open the settings or the menu, normally once a day. The server sees your IP address and the name of the file, and nothing about you or your Mac."),
        ("What it reads", "It reacts to the volume, brightness, keyboard light and Caps Lock keys, and doesn’t see what you type. It checks whether the microphone is muted and never records sound. With your permission it reads the current Focus, and looks in Downloads for files that arrive by AirDrop.")
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Self.parts, id: \.0) { title, text in
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text(text).font(.system(size: 13.5)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled).padding(18).frame(maxWidth: .infinity, alignment: .leading).modifier(AboutCard())
    }
}

private struct Licenses: View {
    var body: some View {
        LicenseCard(name: "Sparkle", use: "Installs updates. MIT License.", file: "Sparkle-LICENSE")
        LicenseCard(name: "Dynamite", use: "This app. WTFPL, version 2.", file: "Dynamite-LICENSE")
    }
}

/// Name and license, and the full text once it's opened.
private struct LicenseCard: View {
    let name: String, use: String, file: String
    @ViewState<Bool> private var open = false
    private var text: String {
        Bundle.main.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "The license text is missing from this build."
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { open.toggle() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.system(size: 14, weight: .medium))
                        Text(use).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 18).padding(.vertical, 12).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                Text(text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.bottom, 18)
            }
        }
        .modifier(AboutCard())
    }
}
