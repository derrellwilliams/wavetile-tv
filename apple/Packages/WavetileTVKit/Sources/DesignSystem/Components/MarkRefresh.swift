#if os(iOS)
import SwiftUI
import UIKit

public extension View {
    /// Pull to refresh with the Wavetile wave instead of the system spinner.
    ///
    /// Keeps the system's pull mechanics (threshold, haptic, holding content down while
    /// refreshing) and only replaces what's drawn: the wave fades in and a ripple swells through it
    /// as you pull, then it ripples briskly until `action` finishes.
    ///
    /// Bumping `trigger` pulls the content down and refreshes as if the user had pulled, with the
    /// same mark (a tap on the selected tab uses this). It does nothing while a refresh is running.
    func markRefreshable(trigger: Int = 0, action: @escaping @Sendable () async -> Void) -> some View {
        modifier(MarkRefreshModifier(trigger: trigger, action: action))
    }
}

/// How far a `markRefreshable` screen is pulled and whether it's refreshing, for views that move
/// with the pull (the cube in Home's bar). The screen's content finds it in the environment.
@MainActor @Observable public final class RefreshPulse {
    /// The pull as a fraction of the distance that starts a refresh; past 1 when pulled further.
    public fileprivate(set) var progress: CGFloat = 0
    public fileprivate(set) var isRefreshing = false
}

public extension EnvironmentValues {
    /// The pull to refresh of the screen this view is on, if it has one.
    @Entry var refreshPulse: RefreshPulse? = nil
}

private struct MarkRefreshModifier: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: Int
    let action: @Sendable () async -> Void

    @State private var pull: CGFloat = 0
    @State private var pulse = RefreshPulse()
    @State private var refreshStart: Date?
    @State private var startRipple = Ripple()
    /// Where the wave stopped when the refresh finished; held while it fades so it doesn't jump
    /// back to the pull-driven shape. Cleared once the content has settled.
    @State private var endRipple: Ripple?
    /// The top inset at rest. The refresh control adds its own inset while refreshing; measuring
    /// from this keeps the mark from jumping up when it does.
    @State private var restingInset: CGFloat?
    /// The bottom of the compact navigation bar, in the window. A large title travels down with
    /// the content, so the pull opens its gap here, above the title, not above the content.
    @State private var barBottom: CGFloat?
    /// The indicator layer's top in the window (the screen's top: it ignores the safe area).
    /// `restingInset` and `barBottom` are measured from the window's top too.
    @State private var overlayTop: CGFloat = 0
    /// Makes sure the content goes back up when a refresh finishes.
    @State private var settler = PullSettler()

    /// The height kept for the wave, with room for its tallest swell.
    private static let height: CGFloat = 28
    /// About how far the system's refresh control is pulled before it starts a refresh.
    private static let threshold: CGFloat = 100
    /// How deep the ripple gets by the threshold, and stays while refreshing.
    private static let strength = 0.45
    /// Seconds for the ripple to cross the wave while refreshing: quick, so it reads as busy.
    private static let period = 0.8
    /// The least time a refresh runs. A refresh started by `trigger` pulls the
    /// content down with a 0.3s animation; ending before that lands leaves the content stuck down.
    private static let shortestRefresh = 0.52

    init(trigger: Int, action: @escaping @Sendable () async -> Void) {
        self.trigger = trigger
        self.action = action
        Self.hideSystemSpinner
    }

    /// SwiftUI's `refreshable` is backed by `UIRefreshControl`; clear its tint so only the mark shows.
    private static let hideSystemSpinner: Void = {
        UIRefreshControl.appearance().tintColor = .clear
    }()

    func body(content: Content) -> some View {
        content
            .environment(\.refreshPulse, pulse)
            .onScrollGeometryChange(for: PullGeometry.self) { geometry in
                PullGeometry(offset: geometry.contentOffset.y, inset: geometry.contentInsets.top)
            } action: { _, position in
                let idle = refreshStart == nil && endRipple == nil
                if idle, position.isAtRest || restingInset == nil { restingInset = position.inset }
                pull = max(0, -(position.offset + (restingInset ?? position.inset)))
                if pull == 0 { endRipple = nil }
                let progress = pull / Self.threshold
                if pulse.progress != progress { pulse.progress = progress }
            }
            .refreshable {
                endRipple = nil
                startRipple = pulledRipple
                let start = Date.now
                refreshStart = start
                settler.refreshStarted()
                pulse.isRefreshing = true
                // In its own task: SwiftUI cancels this one as soon as the screen redraws, which would
                // cut the action (and the shortest time) off.
                let action = action
                await Task {
                    async let shortest: Void? = try? Task.sleep(for: .seconds(Self.shortestRefresh))
                    await action()
                    _ = await shortest
                }.value
                pulse.isRefreshing = false
                endRipple = refreshRipple(since: start, at: .now)
                refreshStart = nil
                settler.settle(restingInset: restingInset) { inset in
                    endRipple = nil
                    guard let inset else { return }
                    restingInset = inset
                    pull = 0
                    pulse.progress = 0
                }
            }
            .overlay(alignment: .top) {
                indicator
                    .frame(maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { overlayTop = $0 }
                    .ignoresSafeArea(edges: .top)
            }
            .background { RefreshTrigger(value: trigger, settler: settler) }
            .background {
                CompactBarProbe(isMeasuring: pull == 0 && refreshStart == nil) { bottom in
                    // A late measurement once a pull has begun would catch the bar mid-stretch.
                    guard pull == 0, refreshStart == nil else { return }
                    // Keeps the last measurement if the bar can't be found for a moment.
                    if let bottom { barBottom = bottom }
                }
            }
    }

    /// The wave at one moment: how many times the ripple has crossed it, and how deep it is.
    private struct Ripple {
        var crossings = 0.0
        var strength = 0.0
    }

    /// Follows the finger. Reduce Motion holds the resting line throughout.
    private var pulledRipple: Ripple {
        guard !reduceMotion else { return Ripple() }
        let progress = Double(pull / Self.threshold)
        return Ripple(crossings: progress, strength: Self.strength * min(1, progress))
    }

    /// Carries on from the pull's ripple, deepening to full strength (a refresh started by a tab
    /// tap begins with a flat line).
    private func refreshRipple(since start: Date, at date: Date) -> Ripple {
        guard !reduceMotion else { return Ripple() }
        let elapsed = date.timeIntervalSince(start)
        return Ripple(
            crossings: startRipple.crossings + elapsed / Self.period,
            strength: startRipple.strength + (Self.strength - startRipple.strength) * WaveMark.rampIn(elapsed)
        )
    }

    /// Grows in with the pull, from 60% to full size before the refresh threshold, so there's
    /// no jump when the refresh starts.
    private var pullScale: CGFloat {
        refreshStart != nil ? 1 : 0.6 + 0.4 * min(1, pull / 50)
    }

    private var indicator: some View {
        TimelineView(.animation(paused: refreshStart == nil || reduceMotion)) { context in
            let ripple = refreshStart.map { refreshRipple(since: $0, at: context.date) } ?? endRipple ?? pulledRipple
            Canvas { canvas, size in
                WaveMark.draw(
                    in: &canvas, width: size.width, center: CGPoint(x: size.width / 2, y: size.height / 2),
                    swell: WaveMark.swell(at: ripple.crossings, period: 1, strength: ripple.strength),
                    color: theme.palette.accent, lineWidth: WavetileMark.strokeWidth
                )
            }
        }
        .frame(width: theme.artwork.refreshWave, height: Self.height)
        .scaleEffect(pullScale)
        // Centered in the gap the pull opens under the bar (above the large title, if any).
        .offset(y: (barBottom ?? restingInset ?? 0) - overlayTop + max(0, pull / 2 - Self.height / 2))
        .opacity(refreshStart != nil ? 1 : min(1, Double(pull / 60)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Starts the system refresh control (which SwiftUI's `refreshable` installs on the scroll view)
/// each time `value` changes: pulls the content down by the control's height, then fires it.
/// Also keeps that control's own spinner from being drawn, so only the mark shows.
private struct RefreshTrigger: UIViewRepresentable {
    let value: Int
    let settler: PullSettler

    final class Coordinator {
        var last: Int
        init(last: Int) { self.last = last }
    }

    /// Looks for the refresh control whenever it lands in a window or is laid out: SwiftUI can
    /// install the control after this view appears.
    final class Anchor: UIView {
        var settler: PullSettler?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.hideSystemSpinner() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            hideSystemSpinner()
        }

        /// The clear tint (`MarkRefreshModifier.hideSystemSpinner`) isn't enough: a refresh
        /// started from code draws the spinner in its default color. An empty mask hides
        /// whatever the control draws, and UIKit never resets it; the control still tracks the
        /// pull and holds the content down.
        @discardableResult
        func hideSystemSpinner() -> UIScrollView? {
            guard let scroll = RefreshTrigger.scrollView(near: self), let control = scroll.refreshControl
            else { return nil }
            settler?.scroll = scroll
            control.tintColor = .clear
            if control.layer.mask == nil { control.layer.mask = CALayer() }
            return scroll
        }

        /// Pulls the content down by the control's height, then fires it.
        func beginRefreshing() {
            guard let scroll = hideSystemSpinner(), let control = scroll.refreshControl, !control.isRefreshing
            else { return }
            let top = -scroll.adjustedContentInset.top
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top - control.frame.height), animated: true)
            control.beginRefreshing()
            control.sendActions(for: .valueChanged)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(last: value) }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.settler = settler
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {
        view.settler = settler
        let fire = context.coordinator.last != value
        context.coordinator.last = value
        DispatchQueue.main.async { [weak view] in
            if fire { view?.beginRefreshing() } else { view?.hideSystemSpinner() }
        }
    }

    /// The scroll view that has a refresh control, in this screen's view controller.
    fileprivate static func scrollView(near view: UIView) -> UIScrollView? {
        var responder: UIResponder? = view
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard let root = (responder as? UIViewController)?.view else { return nil }
        var queue = [root]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if let scroll = next as? UIScrollView, scroll.refreshControl != nil { return scroll }
            queue.append(contentsOf: next.subviews)
        }
        return nil
    }
}

/// Brings the content back up after a refresh when UIKit doesn't. Ending the refresh control should
/// animate the content to the top, but on a device that sometimes never happens after a refresh
/// started by a tab tap (seen in the music app, 1.0.5): the refresh is over and the page stays pulled
/// down, mark included, until it's scrolled. A settle that works is left alone.
@MainActor private final class PullSettler {
    weak var scroll: UIScrollView?
    private var task: Task<Void, Never>?
    /// The scroll view's width when the refresh started; a resting inset is only good for that width.
    private var startWidth: CGFloat?

    /// Long enough for a working settle (0.3s, eased) to have visibly moved between two looks.
    private static let interval = Duration.milliseconds(100)
    private static let looks = 30

    func refreshStarted() {
        task?.cancel()
        startWidth = scroll?.bounds.width
    }

    /// Watches the content until it's back up, moving it there if it stands still. `onSettled` gets
    /// the top inset the content rests at, or nil if it has been scrolled further down.
    func settle(restingInset: CGFloat?, onSettled: @escaping (CGFloat?) -> Void) {
        task?.cancel()
        task = Task {
            var last = scroll?.contentOffset.y
            var moves = 0
            for look in 1...Self.looks {
                try? await Task.sleep(for: Self.interval)
                guard !Task.isCancelled, let scroll else { return }
                // Under a finger, or on its way back from one: UIKit brings that up itself.
                guard !scroll.isTracking, !scroll.isDecelerating else { continue }
                if look > 1, let control = scroll.refreshControl, control.isRefreshing { control.endRefreshing() }

                // The control's inset can outlast it, so its own top isn't always the resting one.
                var inset = scroll.adjustedContentInset.top
                if let restingInset, scroll.bounds.width == startWidth { inset = min(inset, restingInset) }
                let offset = scroll.contentOffset.y
                if offset >= -inset - 0.5 {
                    onSettled(offset <= -inset + 0.5 ? inset : nil)
                    return
                }
                defer { last = offset }
                if let last, abs(offset - last) > 0.5 { continue }
                moves += 1
                // Without the animation if that doesn't take either.
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: -inset), animated: moves < 3)
            }
        }
    }
}

/// Reports the bottom of the compact navigation bar this screen is in (in the window), or nil
/// outside a navigation stack. Only while `isMeasuring` (at rest).
private struct CompactBarProbe: UIViewRepresentable {
    let isMeasuring: Bool
    let report: (CGFloat?) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard isMeasuring else { return }
        let report = report
        // After layout, so the bar reflects this screen, and again shortly after: a bar can
        // finish laying out a moment after the screen first appears.
        for delay in [0, 0.3, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in
                guard let view else { return }
                report(Self.compactBarBottom(near: view))
            }
        }
    }

    /// The bar's frame includes its large title, so its compact part is measured from its
    /// pieces: the compact row is the shallowest of them (the background reaches up under the
    /// status bar, so it's skipped; the large title sits below the row).
    private static func compactBarBottom(near view: UIView) -> CGFloat? {
        var responder: UIResponder? = view
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard let bar = (responder as? UIViewController)?.navigationController?.navigationBar,
              !bar.isHidden, let window = bar.window
        else { return nil }
        let rowBottom = bar.subviews
            .filter { !$0.isHidden && $0.frame.minY >= 0 && $0.frame.height > 0 }
            .map(\.frame.maxY)
            .min() ?? bar.bounds.height
        return bar.convert(CGPoint(x: 0, y: rowBottom), to: window).y
    }
}

private struct PullGeometry: Equatable {
    var offset: CGFloat
    var inset: CGFloat

    var isAtRest: Bool { abs(offset + inset) < 0.5 }
}
#endif
