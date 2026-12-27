import DesignSystem
import SwiftUI

struct MainTabView: View {
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    let app: AppModel
    let signedIn: AppModel.SignedIn
    @State private var paths: [AppTab: NavigationPath] = [:]
    /// A failed action's message, shown as an alert.
    @State private var errorMessage: String?
    @State private var actions = AppActions()
    /// Bumped per tab when its tab is tapped while already selected: back to the root, then a refresh.
    @State private var reselects: [AppTab: Int] = [:]
    @State private var selection: AppTab = DebugFlags.initialTab
    // Debug launch argument `-openSettings` starts with the drawer open (screenshots, design review).
    @State private var showSettings = DebugFlags.openSettings
    /// Whether each tab's navigation stack is showing its root screen (drives edge-swipe-to-open).
    @State private var atRoot: [AppTab: Bool] = [:]

    enum AppTab: String, Hashable { case home, library, kids, downloaded, search }

    var body: some View {
        SideDrawer(isOpen: $showSettings, edgeSwipeEnabled: atRoot[selection, default: true]) {
            tabs.environment(\.actions, actions)
        } drawer: {
            SettingsDrawer(app: app, session: signedIn.session)
        }
        .environment(signedIn.library)
        .environment(Connectivity.shared)
        .debugGridOverlay()
        .fullScreenCover(isPresented: Binding(get: { signedIn.player.showsBackdrop }, set: { if !$0, !signedIn.player.isInPictureInPicture { signedIn.player.close() } })) {
            PlayerScreen(model: signedIn.player)
                // Always dark: it sits on black, whatever the app's theme.
                .environment(\.theme, .dark)
        }
        .alert("Something Went Wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            actions.openProfile = { showSettings = true }
            actions.showError = { errorMessage = $0 }
            actions.play = { [player = signedIn.player] item, fromStart in player.play(item, fromStart: fromStart) }
        }
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await signedIn.library.loadAccount() }
        }
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            Tab(value: .home) {
                HomeView(model: signedIn.home, path: path(.home), reselects: reselects[.home, default: 0])
                    .environment(\.tabRootReporter, reporter(for: .home))
            } label: {
                tabLabel("Home", icon: Image(uiImage: WavetileMark.uiImage(color: theme.palette.accent)))
            }
            Tab(value: .library) {
                LibraryView(path: path(.library), reselects: reselects[.library, default: 0])
                    .environment(\.tabRootReporter, reporter(for: .library))
            } label: {
                tabLabel("Library", glyph: .library)
            }
            Tab(value: .kids) {
                KidsView(home: signedIn.home, path: path(.kids), reselects: reselects[.kids, default: 0])
                    .environment(\.tabRootReporter, reporter(for: .kids))
            } label: {
                tabLabel("Kids", glyph: .kids)
            }
            Tab(value: .downloaded) {
                upcoming("Downloaded", "What you can watch without a connection.", tab: .downloaded)
            } label: {
                tabLabel("Downloads", glyph: .downloads)
            }
            Tab(value: .search, role: .search) {
                SearchView(path: path(.search), reselects: reselects[.search, default: 0])
                    .environment(\.tabRootReporter, reporter(for: .search))
            } label: {
                tabLabel("Search", glyph: .search)
            }
        }
        .tabBarMinimizeBehavior(.never)
    }

    private func path(_ tab: AppTab) -> Binding<NavigationPath> {
        Binding(get: { paths[tab] ?? NavigationPath() }, set: { paths[tab] = $0 })
    }

    private func upcoming(_ title: String, _ message: String, tab: AppTab) -> some View {
        UpcomingTab(title: title, message: message)
            .environment(\.tabRootReporter, reporter(for: tab))
    }

    /// The tab selection; TabView sets it again when the selected tab is tapped, which
    /// means back to the root and, where the tab refreshes, a refresh.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { tab in
                if tab == selection { reselects[tab, default: 0] += 1 }
                selection = tab
            }
        )
    }

    /// Icon only; the title is VoiceOver's name for the tab.
    private func tabLabel(_ title: String, glyph: Glyph) -> some View {
        tabLabel(title, icon: glyph.image(color: theme.palette.accent))
    }

    private func tabLabel(_ title: String, icon: Image) -> some View {
        // The glass tab bar forces template colors, so icons come with the accent baked in.
        icon.accessibilityLabel(title)
    }

    private func reporter(for tab: AppTab) -> TabRootReporter {
        TabRootReporter { isRoot in atRoot[tab] = isRoot }
    }
}

/// A tab whose screens aren't built yet: its title and what it will hold.
private struct UpcomingTab: View {
    @Environment(\.theme) private var theme
    let title: String
    let message: String

    var body: some View {
        NavigationStack {
            ScrollView {
                EmptyPrompt("Not Built Yet", message: message)
                    .padding(.top, theme.grid.headSpace)
            }
            .themedBackground()
            .navigationTitle(title)
            .tabRootChrome()
        }
    }
}

/// Lets a tab's root screen report whether it's visible, i.e. nothing is pushed on top of it.
struct TabRootReporter {
    var report: (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    @Entry var tabRootReporter = TabRootReporter()
}

extension View {
    /// A tap on the already-selected tab (`reselects` counts them), one step per tap, never two
    /// at once: from a pushed screen, back to the tab's root; at the root but scrolled down, to
    /// the top; at the top, `refresh`. Binds `scrollPosition` to the tab's scroll view and tracks
    /// whether it is at the top. Attach it to the scroll view (Search: to the container of its
    /// lists). A tab with no `refresh` scrolls on every tap, so a stale at-top value (a scroll
    /// view swapped out) can't swallow one.
    func onTabReselect(_ reselects: Int, path: Binding<NavigationPath>, scrollPosition: Binding<ScrollPosition>, refresh: (() -> Void)? = nil) -> some View {
        modifier(TabReselect(reselects: reselects, path: path, scrollPosition: scrollPosition, refresh: refresh))
    }
}

enum DebugFlags {
    #if DEBUG
    static let openSettings = ProcessInfo.processInfo.arguments.contains("-openSettings")
    /// `-sampleLibrary` runs signed in to a made-up library, without a server.
    static let sampleLibrary = ProcessInfo.processInfo.arguments.contains("-sampleLibrary")
    /// `-sampleLoad 20` makes the sample library take that many seconds to load (to look at a refresh).
    static let sampleLoadSeconds = max(UserDefaults.standard.double(forKey: "sampleLoad"), 2)
    /// `-tab library` starts on that tab.
    static let initialTab: MainTabView.AppTab = UserDefaults.standard.string(forKey: "tab").flatMap(MainTabView.AppTab.init) ?? .home
    /// `-gridOverlay` draws the layout grid over the app.
    static let gridOverlay = ProcessInfo.processInfo.arguments.contains("-gridOverlay")
    /// `-showSignIn` opens the sign-in screen without signing the real account out. For looking only:
    /// it runs on a stand-in app, so signing in there doesn't open the main UI.
    static let showSignIn = ProcessInfo.processInfo.arguments.contains("-showSignIn")
    #else
    static let openSettings = false
    static let initialTab: MainTabView.AppTab = .home
    static let gridOverlay = false
    #endif
}

extension View {
    /// Draws `GridOverlay` on top with the `-gridOverlay` debug flag. Sheets cover it.
    func debugGridOverlay() -> some View {
        overlay { if DebugFlags.gridOverlay { GridOverlay().overlay(alignment: .bottomLeading) { GridOverlayCaption() } } }
    }
}

/// What the layout was told, over the drawn grid: columns, content width and where the bars are.
private struct GridOverlayCaption: View {
    @Environment(\.theme) private var theme
    @Environment(\.gridContentWidth) private var contentWidth
    @Environment(\.hasSideBar) private var hasSideBar

    var body: some View {
        Text("\(Int(theme.grid.columns(in: contentWidth))) columns in \(Int(contentWidth)) · \(hasSideBar ? "side" : "top") bar")
            .textStyle(.monoCaption)
            .foregroundStyle(theme.palette.accent)
            .background(theme.palette.background)
    }
}

/// See `View.onTabReselect`.
private struct TabReselect: ViewModifier {
    @Environment(\.theme) private var theme
    let reselects: Int
    @Binding var path: NavigationPath
    @Binding var scrollPosition: ScrollPosition
    let refresh: (() -> Void)?
    @State private var isAtTop = true

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // Pulled past the top (a refresh in progress) counts as the top.
                geometry.contentOffset.y + geometry.contentInsets.top <= 2
            } action: { _, atTop in
                isAtTop = atTop
            }
            .onChange(of: reselects) {
                if !path.isEmpty {
                    path = NavigationPath()
                } else if let refresh, isAtTop {
                    refresh()
                } else {
                    withAnimation(theme.motion.smooth) { scrollPosition.scrollTo(edge: .top) }
                }
            }
    }
}
