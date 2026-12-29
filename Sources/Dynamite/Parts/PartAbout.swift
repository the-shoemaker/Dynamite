import SwiftUI

// About, the same in every app. Part of AppParts: change it there, never inside an app.
// From top to bottom: icon in the light of its own colours, name, version, Quit (Mac), updates (Mac), links, the last two versions.
// Privacy, acknowledgements and all release notes are pages of their own.
//
//     let about = PartApp(name: "EyeDrop", icon: Image(nsImage: NSApp.applicationIconImage), glow: [.orange, .pink],
//         privacy: [.init("On your Mac", "EyeDrop has no account, no ads and no tracking.")], policy: URL(string: "https://nsbmedia.ch/datenschutz/eyedrop"),
//         credits: [.init("Sparkle", "Finds and installs updates.", terms: "MIT License", url: …, licence: text)],
//         releases: Release.all.map { … }, support: …, website: …, source: …)
//     PartAbout(about, page: id, updates: PartUpdates(…))

struct PartApp {
    struct Text: Identifiable {
        let title: String, text: String
        var id: String { title }
        init(_ title: LocalizedStringResource, _ text: LocalizedStringResource) { self.title = title.text; self.text = text.text }
    }
    struct Credit: Identifiable {
        let name: String, about: String, terms: String, url: URL?, licence: String?
        var id: String { name }
        init(_ name: String, _ about: LocalizedStringResource, terms: LocalizedStringResource, url: URL? = nil, licence: String? = nil) {
            self.name = name; self.about = about.text; self.terms = terms.text; self.url = url; self.licence = licence
        }
    }
    struct Release: Identifiable {
        let version: String, day: Date?, hasTime: Bool, headline: String, new: [String], better: [String], fixed: [String]
        var id: String { version }
        /// When it came out, "28.12.2026, 17:59", because there can be several versions in a day. Without a known time only the day.
        var released: String? { day.map { hasTime ? PartDate.dayAndTime($0).replacingOccurrences(of: " PM", with: "\u{a0}PM").replacingOccurrences(of: " AM", with: "\u{a0}AM") : PartDate.day($0) } }
        /// `day` as "2026-12-28 17:59" in Swiss time, which everybody sees in their own. "2026-12-28" if the time isn't known. Nil until it is out.
        init(_ version: String, day: String?, headline: String, new: [String] = [], better: [String] = [], fixed: [String] = []) {
            self.version = version; let exact = day.flatMap(PartDate.moment); self.day = exact ?? day.flatMap(PartDate.from); hasTime = exact != nil; self.headline = headline; self.new = new; self.better = better; self.fixed = fixed
        }
    }

    /// The icon is 128 points big in About, so on an iPhone it needs at least 384 pixels, better 1024. The one that comes with an iPhone app by itself only has 120 and gets blurry:
    /// put a big one into the asset catalog.
    let name: String, icon: Image
    /// One or two colours from the icon.
    let glow: [Color]
    var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    var build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    var privacy: [Text], policy: URL?
    var credits: [Credit] = []
    /// Small, below all credits, for example that the app has nothing to do with the maker of a server it works with. Translated already.
    var creditsNote: String?
    /// Newest first.
    var releases: [Release]
    var support = URL(string: "https://nsbmedia.ch/support"), website: URL?, source: URL?
    /// iPhone and iPad: what "Share" passes on.
    var share: URL?
    /// A big logo of the app's own at the top of About instead of the icon, in the size it brings along, for example `{ AnyView(BigLogo()) }`. Drawn with shapes, or a picture with three times as many pixels as points.
    /// If it moves, it has to stand still with Reduce Motion. The welcome and the update screens keep the icon.
    var logo: (@MainActor @Sendable () -> AnyView)?
}

/// Mac: what the app's own updater knows right now. Made anew whenever that changes.
struct PartUpdates {
    var available: String?, lastChecked: Date?, problem: String?, isChecking = false
    var automatic: Binding<Bool>, installs: Binding<Bool>?
    let check: () -> Void
}

struct PartAbout: View {
    let app: PartApp, page: String, updates: PartUpdates?, quit: () -> Void
    /// `page`: "about", "about/privacy", "about/credits" or "about/releases".
    init(_ app: PartApp, page: String = "about", updates: PartUpdates? = nil, quit: (() -> Void)? = nil) {
        self.app = app; self.page = page; self.updates = updates
        #if os(macOS)
        self.quit = quit ?? { NSApp.terminate(nil) }
        #else
        self.quit = {}
        #endif
    }
    static let pages = ["about", "about/privacy", "about/credits", "about/releases"]

    var body: some View {
        switch page {
        case "about/privacy": PartPrivacy(app: app)
        case "about/credits": PartCredits(app: app)
        case "about/releases": PartPage(partSay("All Release Notes", "Alle Versionen")) { ForEach(app.releases) { PartReleaseCard(release: $0) } }
        default: main
        }
    }

    private var main: some View {
        PartPage(partSay("About", "Über"), showsTitle: false) {
            hero
            VStack(spacing: 14) {
                #if os(macOS)
                if let updates { PartUpdateCard(updates: updates) }
                #endif
                links
            }
            if !app.releases.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SwiftUI.Text(partSay("What’s New", "Was ist neu")).font(.title2.bold()).accessibilityAddTraits(.isHeader).partSpot("news").padding(.leading, PartStyle.inset)
                    ForEach(app.releases.prefix(2)) { PartReleaseCard(release: $0) }
                    if app.releases.count > 2 { PartCard(icons: true) { PartLink(partSay("All Release Notes", "Alle Versionen"), "clock.arrow.circlepath", page: "about/releases") } }
                }
            }
        }
    }

    // MARK: Icon, name, version and Quit

    #if os(macOS)
    private static let nameFont = Font.system(size: 28, weight: .bold), versionFont = Font.system(size: 15, weight: .medium)
    #else
    private static let nameFont = Font.title.bold(), versionFont = Font.subheadline.weight(.medium)
    #endif
    private var hero: some View {
        VStack(spacing: 5) {
            Group {
                if let logo = app.logo { logo() }
                else { app.icon.resizable().scaledToFit().frame(width: 128, height: 128).shadow(color: .black.opacity(0.22), radius: 14, y: 7) }
            }
            .background { PartGlow(colours: app.glow) }
            .padding(.bottom, 8).accessibilityHidden(true)
            SwiftUI.Text(verbatim: app.name).font(Self.nameFont).accessibilityAddTraits(.isHeader).partTopMarker()
            SwiftUI.Text(partSay("Version", "Version") + " " + app.version).font(Self.versionFont).monospacedDigit().textSelection(.enabled).help("Build " + app.build)
            if let first = app.releases.first, first.version == app.version, let released = first.released {
                SwiftUI.Text(partSay("Released %@", "Erschienen am %@", released)).font(.subheadline).foregroundStyle(.secondary)
            }
            #if os(macOS)
            Button(action: quit) {
                Label(partSay("Quit %@", "%@ beenden", app.name), systemImage: "power").padding(.horizontal, 6)
            }
            .controlSize(.large).partSpot("quit").padding(.top, 12)
            #endif
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private var links: some View {
        PartCard(icons: true) {
            PartLink(partSay("Privacy", "Datenschutz"), "hand.raised", page: "about/privacy")
            if !app.credits.isEmpty { PartLink(partSay("Acknowledgements", "Mitwirkende und Lizenzen"), "heart.text.square", page: "about/credits") }
            if let url = app.support { PartLink(partSay("Help and Feedback", "Hilfe und Feedback"), "questionmark.bubble", url: url).partSpot("support") }
            if let url = app.website { PartLink("Website", "globe", url: url).partSpot("website") }
            if let url = app.source { PartLink(partSay("Source Code", "Quellcode"), "chevron.left.forwardslash.chevron.right", url: url).partSpot("source") }
            #if os(iOS)
            if let url = app.share {
                ShareLink(item: url) { HStack { Label(partSay("Share %@", "%@ teilen", app.name), systemImage: "square.and.arrow.up"); Spacer(minLength: 0) } }.buttonStyle(PartRowButtonStyle())
            }
            #endif
        }
    }
}

/// The icon's colours as a soft light behind it, up to the top edge of the window. It scrolls with the page.
private struct PartGlow: View {
    let colours: [Color]
    var body: some View {
        ZStack {
            light(colours.first ?? .accentColor, 0.42).offset(x: colours.count > 1 ? -70 : 0)
            if colours.count > 1 { light(colours[1], 0.34).offset(x: 80, y: 20) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func light(_ colour: Color, _ strength: Double) -> some View {
        RadialGradient(stops: [.init(color: colour.opacity(strength), location: 0), .init(color: colour.opacity(strength * 0.62), location: 0.35),
                               .init(color: colour.opacity(strength * 0.2), location: 0.7), .init(color: colour.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: 300)
            .frame(width: 600, height: 600)
    }
}

#if os(macOS)
private struct PartUpdateCard: View {
    let updates: PartUpdates
    var body: some View {
        PartCard(icons: true) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 15)).frame(width: PartStyle.icon).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(updates.available.map { partSay("Version %@ Is Available", "Version %@ ist da", $0) } ?? partSay("Updates", "Updates"))
                    Text(updates.problem ?? updates.lastChecked.map { partSay("Last checked: ", "Zuletzt gesucht: ") + PartDate.recent($0) } ?? partSay("Not checked yet", "Noch nicht gesucht"))
                        .font(.partSmall).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if updates.isChecking { ProgressView().controlSize(.small) }
                if updates.available != nil { Button(partSay("Update…", "Aktualisieren …"), action: updates.check).buttonStyle(.borderedProminent) }
                else { Button(partSay("Check Now", "Jetzt suchen"), action: updates.check).disabled(updates.isChecking) }
            }
            .partSpot("updates")
            Toggle(partSay("Check Automatically", "Automatisch suchen"), isOn: updates.automatic).padding(.leading, PartStyle.icon + 12).partSpot("updates.automatic")
            if let installs = updates.installs {
                Toggle(partSay("Download and Install Automatically", "Automatisch laden und installieren"), isOn: installs).padding(.leading, PartStyle.icon + 12)
                    .disabled(!updates.automatic.wrappedValue).partSpot("updates.installs")
            }
        }
    }
}
#endif

// MARK: - What a version brought

struct PartReleaseCard: View {
    let release: PartApp.Release
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(release.headline).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 12)
                    Text(release.version).font(.caption.weight(.semibold)).monospacedDigit().padding(.horizontal, 9).padding(.vertical, 3).background(Color.primary.opacity(0.1), in: .capsule)
                }
                if let released = release.released { Text(released).font(.partSmall).foregroundStyle(.secondary) }
            }
            group(partSay("New", "Neu"), "sparkles", release.new)
            group(partSay("Better", "Besser"), "wand.and.rays", release.better)
            group(partSay("Fixed", "Behoben"), "checkmark.circle", release.fixed)
        }
        .padding(PartStyle.inset + 2).frame(maxWidth: .infinity, alignment: .leading).partCard()
    }
    @ViewBuilder private func group(_ title: String, _ symbol: String, _ notes: [String]) -> some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(notes, id: \.self) { note in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(.tertiary).frame(width: 4, height: 4).offset(y: -4).accessibilityHidden(true)
                        Text(note).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Privacy and acknowledgements

private struct PartPrivacy: View {
    let app: PartApp
    var body: some View {
        PartPage(partSay("Privacy", "Datenschutz")) {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(app.privacy) { part in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(part.title).font(.headline).accessibilityAddTraits(.isHeader)
                        Text(part.text).lineSpacing(2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(PartStyle.inset + 2).frame(maxWidth: .infinity, alignment: .leading).partCard()
            if let policy = app.policy { PartCard { PartLink(partSay("Full Privacy Policy", "Ganze Datenschutzerklärung"), url: policy) } }
        }
    }
}

private struct PartCredits: View {
    let app: PartApp
    @StateObject private var open = Open()
    private final class Open: ObservableObject { @Published var name: String? }
    var body: some View {
        PartPage(partSay("Acknowledgements", "Mitwirkende und Lizenzen")) {
            VStack(spacing: 14) {
                ForEach(app.credits) { work in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(work.name).font(.headline)
                            Spacer(minLength: 12)
                            if let url = work.url { Link(url.host() ?? "", destination: url).font(.subheadline) }
                        }
                        Text(work.about).fixedSize(horizontal: false, vertical: true)
                        Text(work.terms).font(.partSmall).foregroundStyle(.secondary)
                        if let licence = work.licence {
                            let isOpen = open.name == work.id
                            Button(isOpen ? partSay("Hide License", "Lizenz ausblenden") : partSay("Show License", "Lizenz anzeigen")) { open.name = isOpen ? nil : work.id }
                                .buttonStyle(.bordered).controlSize(.small).padding(.top, 5)
                            if isOpen { Text(licence).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.top, 6) }
                        }
                    }
                    .padding(PartStyle.inset + 2).frame(maxWidth: .infinity, alignment: .leading).partCard()
                }
                if let note = app.creditsNote { Text(note).font(.partSmall).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, PartStyle.inset + 2) }
            }
        }
    }
}
