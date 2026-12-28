#if os(iOS)
import DesignSystem
import SwiftUI
import UIKit

extension EnvironmentValues {
    /// A `TintedBarIcon` inside a shared tinted capsule draws no circle of its own.
    @Entry var barIconInGroup = false
    /// The bar button is a standard system item (iPhone Duo's side bar): the bar draws its glass,
    /// and its title shows if it moves to the overflow menu.
    @Entry var barItemIsStandard = false
}

/// The cube in Home's bar (`BarMark`). A tap scrolls to the top.
private struct BarMarkButton: View {
    let pulse: RefreshPulse?
    let size: CGFloat
    let onTap: (() -> Void)?

    var body: some View {
        Button { onTap?() } label: {
            BarMark(pulse: pulse)
                .frame(width: size, height: size)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Wavetile TV")
        .accessibilityHint("Scrolls to the top")
    }
}

/// Profile button at top left, a tinted circle like every other bar button. With a profile
/// picture on the server, the picture replaces the icon, on the same circle.
struct ProfileButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.actions) private var actions
    @Environment(\.barItemIsStandard) private var isStandard
    @Environment(LibraryStore.self) private var library: LibraryStore?

    var body: some View {
        Button { actions.openProfile() } label: {
            if library?.avatarURL != nil {
                if isStandard {
                    Label { Text("Profile and Settings") } icon: { SideBarAvatar() }
                } else {
                    AvatarPicture(size: theme.artwork.barAvatar, glyphSize: theme.artwork.barIcon)
                        .modifier(BarButtonShape(shape: .circle, width: TintedBar.size))
                }
            } else {
                TintedBarIcon("Profile and Settings", glyph: .user)
            }
        }
        .barButtonStyle()
        .accessibilityLabel("Profile and Settings")
    }
}

/// A bar button's icon on a circle of Apple's standard glass (iOS 27), or in the tinted circle
/// the main buttons use (Play, Shuffle) on iOS 26. Drawn inside the
/// label: the bar ignores backgrounds added outside a button, and turns an item holding a
/// menu into that menu's button. In iPhone Duo's side bar it's a plain label (`barItemIsStandard`),
/// and `title` names it if the bar runs out of room and moves it to the overflow menu.
struct TintedBarIcon: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.barIconInGroup) private var inGroup
    @Environment(\.barItemIsStandard) private var isStandard
    let title: String
    let glyph: Glyph
    /// Drawn instead of the glyph (the download ring).
    private var custom: AnyView?
    /// Just the icon on a plain 44pt square, for drawing it outside the bar (the system Back).
    /// It's drawn as this view, not by reading `icon` off a bare instance: the environment
    /// (theme, enabled) is only read once the view is installed, and a bare instance reads the defaults.
    var plain = false

    init(_ title: String, glyph: Glyph, plain: Bool = false) {
        self.title = title
        self.glyph = glyph
        self.plain = plain
    }

    /// A drawn icon in place of a glyph, in the accent.
    init(_ title: String, icon: some View) {
        self.title = title
        glyph = .more
        custom = AnyView(icon)
    }

    var body: some View {
        if plain {
            icon
        } else if isStandard {
            if let custom { Label { Text(title) } icon: { custom } } else { Label(title, glyph: glyph) }
        } else {
            icon
                // In a group, the group's capsule is the button.
                .modifier(BarButtonShape(shape: .circle, width: TintedBar.size, isOn: !inGroup))
        }
    }

    private var icon: some View {
        Group {
            if let custom { custom } else { glyph.image }
        }
            .foregroundStyle(theme.palette.accent)
            // In a capsule, the plain button style and `DimmingMenuStyle` dim each item.
            .opacity(isEnabled || inGroup ? 1 : 0.4)
            .frame(width: TintedBar.size, height: TintedBar.size)
    }
}

/// Bar button metrics.
enum TintedBar {
    static let size: CGFloat = 44
    /// iOS 27 buttons are Apple's standard glass, drawn on the button rather than by the bar:
    /// the bar's glass is wider than an item (a pill around a 44pt button), so it's hidden and
    /// each button draws its own circle (or capsule, for a group). iOS 26 draws a tinted circle.
    static var drawsGlass: Bool {
        if #available(iOS 27, *) { true } else { false }
    }

    /// The bar's own glass behind an item: always hidden; buttons draw their own.
    static let glass: Visibility = .hidden
}

/// Sizes an item `width` wide and gives it its glass (or, on iOS 26, its tinted fill).
private struct BarButtonShape<S: Shape>: ViewModifier {
    let shape: S
    let width: CGFloat
    var isOn = true

    func body(content: Content) -> some View {
        if isOn {
            let sized = content
                .frame(width: width, height: TintedBar.size)
                .contentShape(shape)
            if TintedBar.drawsGlass {
                sized.glassEffect(.regular.interactive(), in: shape)
            } else {
                sized.background { TintedBarFill(shape: shape) }
            }
        } else {
            content
        }
    }
}

/// A sheet's Close, Cancel or Done as a bar button (see `TintedBarIcon`).
struct TintedSheetButton: ToolbarContent {
    @Environment(\.hasSideBar) private var hasSideBar
    let title: String
    let glyph: Glyph
    let placement: ToolbarItemPlacement
    let action: () -> Void

    init(_ title: String, glyph: Glyph, placement: ToolbarItemPlacement, action: @escaping () -> Void) {
        self.title = title
        self.glyph = glyph
        self.placement = placement
        self.action = action
    }

    var body: some ToolbarContent {
        if hasSideBar {
            ToolbarItem(placement: placement) {
                Button(title, glyph: glyph, action: action).standardBarItem()
            }
        } else {
            ToolbarItem(placement: placement) {
                Button(action: action) { TintedBarIcon(title, glyph: glyph) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
            }
            .sharedBackgroundVisibility(TintedBar.glass)
        }
    }
}

/// The main buttons' tint as it shows on the page background, but opaque, so bar buttons over
/// artwork (movie and show pages) read the same as on a plain screen.
struct TintedBarFill<S: Shape>: View {
    @Environment(\.theme) private var theme
    let shape: S

    var body: some View {
        shape.fill(theme.palette.background)
            .overlay(shape.fill(theme.palette.tint))
    }
}

/// Bar buttons side by side in one tinted capsule, each with a 44pt tap area.
struct TintedBarCapsule<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.barItemIsStandard) private var isStandard
    @ViewBuilder let content: Content

    var body: some View {
        if isStandard { content } else { capsule }
    }

    private var capsule: some View {
        // An explicit size: the bar sizes custom items from what they report, and a stack of
        // buttons and menus reports only its first, pushing the rest off the screen.
        Group(subviews: content) { items in
            if !items.isEmpty {
                HStack(spacing: 0) {
                    ForEach(items) { item in
                        item.frame(width: TintedBar.size, height: TintedBar.size)
                    }
                }
                .modifier(BarButtonShape(shape: .capsule, width: CGFloat(items.count) * TintedBar.size))
            }
        }
        .buttonStyle(.plain)
        .menuStyle(DimmingMenuStyle())
        .labelStyle(.iconOnly)
        .foregroundStyle(theme.palette.accent)
        .environment(\.barIconInGroup, true)
    }
}

/// Dims a disabled menu the way the plain button style dims a disabled button, so every item
/// in a capsule dims alike.
private struct DimmingMenuStyle: MenuStyle {
    func makeBody(configuration: MenuStyleConfiguration) -> some View {
        DimmingMenu(configuration: configuration)
    }
}

private struct DimmingMenu: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: MenuStyleConfiguration

    var body: some View {
        Menu(configuration).opacity(isEnabled ? 1 : 0.4)
    }
}

extension View {
    /// A detail page's bar: the tinted system Back on the left and the page's buttons in one
    /// capsule on the right. SwiftUI's bar rebuilds an item
    /// as a bar button (dropping the capsule and every button after the first), and the bar
    /// takes the taps of anything floated over it, so the capsule is a UIKit custom bar item.
    func detailBarButtons<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        modifier(DetailBar(buttons: content()))
    }
}

private struct DetailBar<Buttons: View>: ViewModifier {
    @Environment(\.hasSideBar) private var hasSideBar
    let buttons: Buttons

    func body(content: Content) -> some View {
        content
            .tintedSystemBack()
            .background {
                if !hasSideBar {
                    CustomBarItem(content: TintedBarCapsule {
                        buttons
                    })
                }
            }
            .toolbar {
                if hasSideBar { SideBarItems { buttons } }
            }
    }
}

/// A page's buttons in iPhone Duo's side bar: standard items, so the bar stacks them, draws their
/// glass and moves what doesn't fit to its overflow menu.
private struct SideBarItems<Content: View>: ToolbarContent {
    @ViewBuilder let content: Content

    var body: some ToolbarContent {
        if #available(iOS 27.1, *) {
            ToolbarItemGroup(placement: .topBarTrailing) {
                content.standardBarItem()
            }
            .axisBehavior(.verticalPreferred)
        }
    }
}

extension View {
    /// Marks a bar button as a standard item (`barItemIsStandard`), in the accent.
    fileprivate func standardBarItem() -> some View {
        modifier(StandardBarItem())
    }

    /// Plain where the button draws its own glass; the bar's own style in a side bar.
    fileprivate func barButtonStyle() -> some View {
        modifier(BarButtonPlainness())
    }
}

private struct StandardBarItem: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .tint(theme.palette.accent)
            .foregroundStyle(theme.palette.accent)
            .environment(\.barItemIsStandard, true)
    }
}

private struct BarButtonPlainness: ViewModifier {
    @Environment(\.barItemIsStandard) private var isStandard

    func body(content: Content) -> some View {
        if isStandard { content } else { content.buttonStyle(.plain) }
    }
}

/// Puts SwiftUI content in the bar's trailing slot as it's drawn, over the bar's glass.
private struct CustomBarItem<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> Controller {
        Controller(content: Hosted(content: content, environment: context.environment))
    }

    /// The bar moved to the side (the phone folded or turned): its items are SwiftUI's from here.
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.uninstall() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        // The hosting controller sits outside this view tree, so it gets the environment
        // (theme, stores) passed in; read here, so only this item updates when it changes.
        controller.update(Hosted(content: content, environment: context.environment))
    }

    struct Hosted: View {
        let content: Content
        let environment: EnvironmentValues
        var body: some View { content.environment(\.self, environment) }
    }

    final class Controller: UIViewController {
        private let hosting: UIHostingController<Hosted>
        /// The bar item and the view it holds. A new pair for each width: the bar places a custom
        /// item once, from its first size, so a wider capsule in the same item would hang off the
        /// right edge.
        private var slot: (item: UIBarButtonItem, container: SizedBarView)?
        /// True from taking the old item out until the bar has laid out without it.
        private var isReplacing = false
        /// The page whose bar holds the item: `parent` is gone by the time it's taken out.
        private weak var page: UIViewController?

        init(content: Hosted) {
            hosting = UIHostingController(rootView: content)
            hosting.sizingOptions = .intrinsicContentSize
            // Not a child view controller: its view lives in the bar, outside this one's, and
            // UIKit throws on that hierarchy. The environment, passed in, carries traits.
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { fatalError() }

        private var fittingSize: CGSize { hosting.sizeThatFits(in: UIView.layoutFittingExpandedSize) }

        private func makeSlot(size: CGSize) -> (item: UIBarButtonItem, container: SizedBarView) {
            let container = SizedBarView(size: size)
            hosting.view.backgroundColor = .clear
            hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            hosting.view.frame = container.bounds
            container.addSubview(hosting.view)
            let item = UIBarButtonItem(customView: container)
            item.hidesSharedBackground = true
            return (item, container)
        }

        func update(_ content: Hosted) {
            hosting.rootView = content
            // Buttons can arrive after the page loads (an episode, a show's settings).
            let size = fittingSize
            if let current = slot, current.container.size != size {
                if let page = parent, page.navigationItem.rightBarButtonItem === current.item {
                    page.navigationItem.rightBarButtonItem = nil
                    // Put the new item in on the next turn, once the bar has laid out without
                    // the old one, so it isn't placed from the old one's spot.
                    isReplacing = true
                    DispatchQueue.main.async { [weak self] in
                        self?.isReplacing = false
                        self?.install()
                    }
                }
                slot = makeSlot(size: size)
            }
            install()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            install()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            install()
        }

        /// The page's own item, so it slides in and out with the page. SwiftUI also writes the
        /// page's bar items (its toolbar), so this puts the capsule back if they replaced it.
        private func install() {
            guard let page = parent, !isReplacing else { return }
            let size = fittingSize
            // No buttons (an episode still loading): no item, so no empty glass.
            var wanted: UIBarButtonItem?
            if size.width > 0 {
                if slot == nil { slot = makeSlot(size: size) }
                wanted = slot?.item
            }
            guard page.navigationItem.rightBarButtonItem !== wanted else { return }
            page.navigationItem.rightBarButtonItem = wanted
            self.page = page
        }

        func uninstall() {
            isReplacing = true
            if let item = slot?.item, page?.navigationItem.rightBarButtonItem === item {
                page?.navigationItem.rightBarButtonItem = nil
            }
        }
    }
}

/// A custom bar item's view, reporting the size the bar lays it out at.
private final class SizedBarView: UIView {
    let size: CGSize

    init(size: CGSize) {
        self.size = size
        super.init(frame: CGRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { size }
}

extension View {
    /// A list page's bar (Movies, Shows): a tinted Back and, if given, one
    /// button or menu on the right. These keep the bar, so
    /// the large title and its collapse work as usual; one item per side sizes correctly.
    func listBar() -> some View {
        modifier(ListBar(trailing: EmptyView()))
    }

    /// `showsTrailing` false leaves the right side empty (an `if` in the builder would still
    /// make an item, and the bar would draw empty glass for it).
    func listBar<Trailing: View>(showsTrailing: Bool = true, @ViewBuilder trailing: () -> Trailing) -> some View {
        modifier(ListBar(trailing: trailing(), showsTrailing: showsTrailing))
    }

    /// The system Back, with the tan chevron (and on iOS 26, the tinted circle).
    func tintedSystemBack() -> some View {
        background(TintedSystemBack())
    }
}

private struct ListBar<Trailing: View>: ViewModifier {
    @Environment(\.hasSideBar) private var hasSideBar
    let trailing: Trailing
    var showsTrailing = true

    func body(content: Content) -> some View {
        content
            .tintedSystemBack()
            .toolbar {
                if showsTrailing, Trailing.self != EmptyView.self {
                    if hasSideBar {
                        SideBarItems { trailing }
                    } else {
                        ToolbarItem(placement: .topBarTrailing) {
                            trailing.buttonStyle(.plain)
                        }
                        .sharedBackgroundVisibility(TintedBar.glass)
                    }
                }
            }
    }
}

/// Draws the system Back as a `TintedBarIcon`, over the glass iOS keeps behind it. Keeping the system Back (rather than hiding it for a button of our
/// own) keeps everything that comes with it:
/// the edge swipe, iOS 26's swipe from anywhere on the page, and VoiceOver's escape.
/// The chevron image belongs to the whole bar, so every page in the stack is styled (tab roots
/// too, via `tabRootChrome`), each before anything is pushed from it.
private struct TintedSystemBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.style = Style(
            theme: context.environment.theme,
            colorScheme: context.environment.colorScheme,
            scale: context.environment.displayScale
        )
        controller.apply()
    }

    struct Style: Hashable {
        let theme: Theme
        let colorScheme: ColorScheme
        let scale: CGFloat

        @MainActor func render() -> UIImage? {
            let renderer = ImageRenderer(content: TintedBarIcon("Back", glyph: .back, plain: true)
                .background {
                    if !TintedBar.drawsGlass { TintedBarFill(shape: .circle) }
                }
                .environment(\.theme, theme)
                .environment(\.colorScheme, colorScheme))
            renderer.scale = scale
            return renderer.uiImage?.withRenderingMode(.alwaysOriginal)
        }
    }

    final class Controller: UIViewController {
        var style: Style?
        /// Rendered once per style, not on every update.
        private var rendered: (style: Style, image: UIImage)?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        /// Again once the push lands, in case SwiftUI rewrote the page's appearances meanwhile.
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        func apply() {
            guard let style, let navigation = navigationController else { return }
            if rendered?.style != style, let image = style.render() { rendered = (style, image) }
            guard let image = rendered?.image else { return }
            let bar = navigation.navigationBar
            // For any page without appearances of its own, and any bar appearance left unset.
            if bar.backIndicatorImage !== image {
                bar.backIndicatorImage = image
                bar.backIndicatorTransitionMaskImage = image
            }
            // The chevron comes from the bar's appearances (SwiftUI sets the bar's and a page's
            // own), which win over `backIndicatorImage`, so it's set on each of them. Each is
            // written only when its chevron differs, so updates don't restyle the bar.
            var changed = false
            if let new = tinted(bar.standardAppearance, image) { bar.standardAppearance = new; changed = true }
            if let new = tinted(bar.scrollEdgeAppearance, image) { bar.scrollEdgeAppearance = new; changed = true }
            if let new = tinted(bar.compactAppearance, image) { bar.compactAppearance = new; changed = true }
            for page in navigation.viewControllers {
                let item = page.navigationItem
                // A page's Back is the previous page's back item: the chevron alone.
                if item.backButtonDisplayMode != .minimal { item.backButtonDisplayMode = .minimal }
                if let new = tinted(item.standardAppearance, image) { item.standardAppearance = new; changed = true }
                if let new = tinted(item.scrollEdgeAppearance, image) { item.scrollEdgeAppearance = new; changed = true }
                if let new = tinted(item.compactAppearance, image) { item.compactAppearance = new; changed = true }
            }
            // A swap mid-transition could leave the large title laid out without its side margin
            // until the next layout pass; lay the bar out again right away.
            if changed {
                bar.setNeedsLayout()
                bar.layoutIfNeeded()
            }
        }

        /// A copy of `appearance` with `image` as its chevron and the brand titles (SwiftUI's
        /// appearances ignore the title proxy), or nil if it has both already (or there's no appearance).
        private func tinted(_ appearance: UINavigationBarAppearance?, _ image: UIImage) -> UINavigationBarAppearance? {
            let largeTitleFont = BrandFont.largeTitleAttributes[.font] as? UIFont
            guard let appearance,
                  appearance.backIndicatorImage !== image
                  || appearance.largeTitleTextAttributes[.font] as? UIFont != largeTitleFont
            else { return nil }
            let copy = appearance.copy()
            copy.setBackIndicatorImage(image, transitionMaskImage: image)
            copy.largeTitleTextAttributes = BrandFont.largeTitleAttributes
            copy.titleTextAttributes = BrandFont.titleAttributes
            return copy
        }
    }
}

/// A tab root's trailing bar buttons in one capsule.
struct TintedBarGroup<Content: View>: ToolbarContent {
    @ViewBuilder let content: Content

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            TintedBarCapsule { content }
        }
        .sharedBackgroundVisibility(TintedBar.glass)
    }
}

extension View {
    /// Chrome for a tab's root screen, applied to the content *inside* its `NavigationStack`:
    /// the profile button at top left (opens the drawer), and root reporting so the drawer's
    /// edge swipe only works at the root, never fighting the system back gesture.
    /// `showsMark` centers the cube in the bar (Home only), with just the profile button beside it;
    /// `onMarkTap` runs on a tap. `trailing` adds screen buttons; give them `TintedBarIcon` labels.
    func tabRootChrome(showsMark: Bool = false, onMarkTap: (() -> Void)? = nil) -> some View {
        modifier(TabRootChrome(showsMark: showsMark, onMarkTap: onMarkTap, trailing: EmptyView()))
    }

    func tabRootChrome<Trailing: View>(showsMark: Bool = false, onMarkTap: (() -> Void)? = nil, @ViewBuilder trailing: () -> Trailing) -> some View {
        modifier(TabRootChrome(showsMark: showsMark, onMarkTap: onMarkTap, trailing: trailing()))
    }
}

/// The profile button at the top of iPhone Duo's side bar, where Back is on a pushed page.
private struct SideBarProfile: ToolbarContent {
    var body: some ToolbarContent {
        if #available(iOS 27.1, *) {
            ToolbarItem(placement: .topBarLeading) {
                ProfileButton().standardBarItem()
            }
            .axisBehavior(.verticalPreferred)
        }
    }
}

private struct TabRootChrome<Trailing: View>: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.tabRootReporter) private var reporter
    @Environment(\.refreshPulse) private var pulse
    @Environment(\.hasSideBar) private var hasSideBar
    let showsMark: Bool
    let onMarkTap: (() -> Void)?
    let trailing: Trailing

    private static var itemSize: CGFloat { 44 }

    func body(content: Content) -> some View {
        content
            .toolbar {
                // Bar buttons (see `TintedBarIcon`).
                if hasSideBar {
                    SideBarProfile()
                } else {
                    ToolbarItem(placement: .topBarLeading) {
                        ProfileButton()
                    }
                    .sharedBackgroundVisibility(TintedBar.glass)
                }
                // The cube, centered in Home's bar.
                if showsMark {
                    ToolbarItem(placement: .principal) {
                        // Passed in: read here, the pulse comes from the screen's environment.
                        BarMarkButton(pulse: pulse, size: Self.itemSize, onTap: onMarkTap)
                    }
                }
                // The screen's buttons share one capsule; alone, it's a circle.
                if Trailing.self != EmptyView.self {
                    if hasSideBar {
                        SideBarItems {
                            trailing
                        }
                    } else {
                        TintedBarGroup {
                            trailing
                        }
                    }
                }
            }
            // Styles the root's back item before anything is pushed from it.
            .tintedSystemBack()
            // Pushing a screen makes the root disappear; returning makes it reappear.
            .onAppear { reporter.report(true) }
            .onDisappear { reporter.report(false) }
    }
}
#endif
