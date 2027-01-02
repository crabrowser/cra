import AppKit
import CraEngine

/// Settings ▸ Advanced ▸ "Full-screen videos in their own Space" (FullscreenVideoSpaces, not in Arc): a page in its own
/// full screen, alone in a window that is full screen on a Space of its own, beside its browser window's. The page
/// stays its tab's (BrowserManager keeps it, playing, while other tabs are shown there); only its view moves here.
/// The window is named after the page, so Mission Control says which video it is.
@MainActor
final class VideoSpaceWindow: NSObject, NSWindowDelegate {
    let tabID: UUID
    let window: NSWindow
    /// The page's view, while it is here.
    private weak var page: NSView?
    /// Told once the window has left full screen some other way than the page leaving its own (its green button, ⌃⌘F,
    /// Mission Control), failed to go full screen, or closed: the page leaves its full screen and comes home.
    private let onLeft: (UUID) -> Void
    /// Closing on the page's word: the way out of full screen is ours, not the user's.
    private var closing = false
    private var notified = false
    /// Going into full screen: a toggle now would be dropped, so a close waits for the way in to end.
    private var entering = false
    /// Itself, from `close()` until the window has closed. The browser window lets go of it as the page comes home, and
    /// the window's delegate is weak: without this, nothing heard the way out of full screen end, and the window stayed
    /// behind, black and empty, where the tab's card was (#1538).
    private var leaving: VideoSpaceWindow?
    let toast = ShinyToast()
    private let content = VideoSpaceContent()
    /// The browser window's space's colours, for the toast.
    private let theme: SpaceTheme

    /// The video covers the screen at once, without a Space or macOS's animation (Settings ▸ "Full-screen videos without
    /// the animation", FullscreenVideoSpaces.Mode.instant); off, it goes full screen on its own Space.
    private(set) var instant = false
    /// Over the whole of its screen, the menu bar's strip included, and above the menu bar and the Dock.
    var coversScreen: Bool { window.level == InstantVideoWindow.covering && window.frame == window.screen?.frame }
    private var observers: [NSObjectProtocol] = []

    /// A borderless window over the whole of `screen`, above its menu bar and Dock.
    init(tabID: UUID, title: String, covering screen: NSScreen, theme: SpaceTheme, onLeft: @escaping (UUID) -> Void) {
        self.tabID = tabID
        self.onLeft = onLeft
        self.theme = theme
        let covering = InstantVideoWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window = covering
        instant = true
        super.init()
        covering.onToggleFullScreen = { [weak self] in self?.left() }
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.animationBehavior = .none
        window.hasShadow = false
        window.isMovable = false
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = title.isEmpty ? L10n.tr("Video") : title
        window.contentView = content
        // Managed: above the normal level, macOS would otherwise show it on every desktop's way in and out.
        window.collectionBehavior = [.managed, .fullScreenNone]
        window.identifier = Self.identifier
        window.delegate = self
        cover(screen)
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let screen = self.window.screen ?? NSScreen.main else { return }
                self.cover(screen)
            }
        })
    }

    /// The window takes the screen, and the page what is below a camera housing, as in macOS's own full screen.
    private func cover(_ screen: NSScreen) {
        content.topInset = screen.safeAreaInsets.top
        window.setFrame(screen.frame, display: true)
        content.needsLayout = true
    }

    /// `from`: the card the page leaves, on screen, where the window opens before it grows to full screen.
    init(tabID: UUID, title: String, from: NSRect, theme: SpaceTheme, onLeft: @escaping (UUID) -> Void) {
        self.tabID = tabID
        self.onLeft = onLeft
        self.theme = theme
        window = NSWindow(contentRect: from, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = title.isEmpty ? L10n.tr("Video") : title
        window.contentView = content
        // Auxiliary while it opens, so it shows over a browser window that is itself full screen (#277); primary for
        // its own Space as it goes full screen, as a Little Window's page does.
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.identifier = Self.identifier
        window.delegate = self
    }

    /// Moves the page in and takes the window full screen on its own Space.
    func open(page: NSView) {
        self.page = page
        page.removeFromSuperview()
        content.addSubview(page)
        page.isHidden = AppHiddenPages.viewHidden(appHidden: NSApp?.isHidden == true,
                                                  displaysAsleep: DisplaySleepMonitor.shared.isAsleep,
                                                  inOwnSpace: true)
        content.needsLayout = true
        content.layoutSubtreeIfNeeded()
        if instant {
            window.level = InstantVideoWindow.covering
            window.makeKeyAndOrderFront(nil)
            focusPage()
            CraLog.note("video space: covers the screen")
            if let text = ExclusiveAccessNotice.pageFullscreenToast(.enter)?.text {
                toast.show(text, page: content.bounds, in: window, theme: theme)
            }
            return
        }
        window.makeKeyAndOrderFront(nil)
        focusPage()
        window.collectionBehavior.insert(.fullScreenPrimary)
        if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
    }

    /// The page left its full screen (Esc, the player's button, its tab closed): out of full screen, then gone. The page
    /// has gone home already; the black window is what animates out.
    func close() {
        guard !closing else { return }
        closing = true
        leaving = self
        if entering { return }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        } else {
            window.close()
        }
    }

    /// Every video Space's window, for the readout that counts those still on screen (#1538).
    static let identifier = NSUserInterfaceItemIdentifier("cra.videoSpace")

    /// The page is still here: none of the browser window's places has taken it.
    var holdsPage: Bool { page.map { $0.isDescendant(of: content) } ?? false }

    private func focusPage() {
        guard let page, let render = EmbeddedPages.renderView(in: page) else { return }
        window.makeFirstResponder(render)
    }

    private func left() {
        guard !notified, !closing else { return }
        notified = true
        onLeft(tabID)
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        if instant { window.level = InstantVideoWindow.covering }
    }

    /// The user went to another window. On another screen, the video goes on covering its own; on the video's screen
    /// (⌘Tab), that window has to be able to come in front of it.
    func windowDidResignKey(_ notification: Notification) {
        guard instant, !closing else { return }
        if FullscreenVideoSpaces.coveringVideoYields(screen: window.frame, pointer: NSEvent.mouseLocation) { window.level = .normal }
    }

    func windowWillEnterFullScreen(_ notification: Notification) { entering = true }

    /// Clear again before the window shrinks out, so no grey strip rides its top.
    func windowWillExitFullScreen(_ notification: Notification) { updateTitleBarFill(windowFullScreen: false) }

    private func updateTitleBarFill(windowFullScreen: Bool) {
        window.titlebarAppearsTransparent = FullScreenTitleBar.transparent(windowFullScreen: windowFullScreen, pageFullscreen: true)
        FullScreenTitleBarBacking.update(window, backed: FullScreenTitleBar.backed(windowFullScreen: windowFullScreen, pageFullscreen: true))
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        entering = false
        // The page went home while the window was on its way in: now it can come out.
        if closing { window.toggleFullScreen(nil); return }
        CraLog.note("video space: full screen")
        // The bar macOS slides down at the top gets its fill: the video showed behind the lights (#1651).
        updateTitleBarFill(windowFullScreen: true)
        focusPage()
        // Arc's "To exit full screen, press ⎋.", as when a page takes the browser window full screen.
        if let text = ExclusiveAccessNotice.pageFullscreenToast(.enter)?.text {
            toast.show(text, page: content.bounds, in: window, theme: theme)
        }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        entering = false
        CraLog.note("video space: full screen failed")
        if closing { window.close(); return }
        left()
    }

    /// macOS kept the window in full screen: it closes from there rather than stay, empty, on its Space.
    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        CraLog.note("video space: leaving full screen failed")
        updateTitleBarFill(windowFullScreen: true)
        if closing { window.close() }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        CraLog.note("video space: left full screen\(closing ? "" : " (the user)")")
        if closing {
            window.close()
        } else {
            left()
        }
    }

    func windowWillClose(_ notification: Notification) {
        toast.dismiss()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        left()
        leaving = nil
    }
}

/// A borderless window that takes the keyboard, and the whole screen, menu bar's strip included.
private final class InstantVideoWindow: NSWindow {
    /// Over the menu bar and the Dock, under menus.
    static let covering = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
    var onToggleFullScreen: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    /// ⌃⌘F: the way out of the video's full screen.
    override func toggleFullScreen(_ sender: Any?) { onToggleFullScreen?() }
}

/// The Space's window's content: black, the page filling it.
private final class VideoSpaceContent: NSView {
    /// Left black above the page: the camera housing's height.
    var topInset: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let page = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - topInset)
        for v in subviews where v.frame != page { v.frame = page }
    }
}
