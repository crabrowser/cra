import CoreGraphics
import Foundation

/// Settings ▸ Advanced ▸ "Full-screen videos in their own Space" (Discord #ideas, 9 Dec 2026, not in Arc; off by
/// default). A page's own full screen (a video's full-screen button, requestFullscreen) takes the page alone into a
/// window of its own, full screen on its own Space, and the browser window stays as it was: a three-finger swipe or
/// ⌃← / ⌃→ goes between them while the video keeps playing. Its tab stays in the window, says where its video is and
/// goes to it; switching tabs or spaces there leaves the video where it is. Esc, the player's exit button, leaving
/// that Space's full screen or closing the tab brings the page back into its tab. Off, the browser window goes full
/// screen with the page, as in Arc and Chrome (PageFullscreenWindow).
public struct FullscreenVideoSpaces: Equatable, Sendable {
    /// What a page's own full screen does, by the two switches in Settings ▸ Tabs & Links ▸ Behavior ▸ Videos.
    public enum Mode: Equatable, Sendable {
        /// The browser window goes full screen with the page, as in Arc.
        case browserWindow
        /// The page alone, full screen on a Space of its own.
        case ownSpace
        /// The page alone, covering its window's screen at once: no Space of its own, and none of macOS's animation.
        case instant
    }

    /// `windowFullscreen`: the user made the browser window full screen first. The page fills it at once as it is, so
    /// `instant` has nothing to add there. Each switch turns the other off (AppSettings); settings that hold both
    /// all the same (synced from two Macs) keep the older one's way.
    public static func mode(ownSpace: Bool, instant: Bool, windowFullscreen: Bool) -> Mode {
        if ownSpace { return .ownSpace }
        return instant && !windowFullscreen ? .instant : .browserWindow
    }

    /// Whether a covering video gives up its place above the other windows as the user goes to another one. On the
    /// video's screen (⌘Tab) that window has to come in front of it; on another screen the video goes on covering its own.
    public static func coveringVideoYields(screen: CGRect, pointer: CGPoint) -> Bool { screen.contains(pointer) }

    public enum Step: Equatable, Sendable {
        /// Not this setting's: the browser window takes the page full screen, or brings it back (PageFullscreenWindow).
        case window
        /// The page moves out of its tab into a window of its own, which goes full screen on its own Space.
        case open
        /// The page goes back into its tab, and its Space's window closes.
        case close
        /// Nothing changes: the page is in its Space already.
        case stay
    }

    /// The tabs whose page is in a Space of its own.
    public private(set) var tabs: Set<UUID> = []

    public init() {}

    public func contains(_ tab: UUID) -> Bool { tabs.contains(tab) }

    /// A page went in or out of its own full screen. `movable`: Cra holds the page's view and can move it to another
    /// window (Chromium pages; a Safari-engine page's full screen is already WebKit's own window, and a Chrome-style
    /// page lives in Chrome's). `closing`: the browser window is closing or going to the menu bar.
    /// `tabCloses`: the page left its full screen because its tab is closing (⌘W), and it hasn't asked "Leave site?":
    /// it stays in its Space until it is gone, or until it asks and comes home.
    public mutating func page(_ tab: UUID, fullscreen: Bool, setting: Bool, movable: Bool, closing: Bool,
                              tabCloses: Bool = false) -> Step {
        if fullscreen {
            if tabs.contains(tab) { return .stay }
            guard setting, movable, !closing else { return .window }
            tabs.insert(tab)
            return .open
        }
        if tabCloses, tabs.contains(tab) { return .stay }
        return tabs.remove(tab) == nil ? .window : .close
    }

    /// The Space's window left full screen another way (its green button, ⌃⌘F, the Space closed in Mission Control) or
    /// closed. `true`: the page was still in it, and leaves its own full screen as it goes home.
    public mutating func spaceLeft(_ tab: UUID) -> Bool { tabs.remove(tab) != nil }

    /// A tab out of sight in the browser window (another tab or space shown, the window covered) keeps its page in its
    /// own full screen, playing, without Picture in Picture: that page is on screen in its Space. Any other page leaves
    /// its full screen as its tab goes (#636, page-fullscreen-new-tab).
    public func keepsPage(whenLeaving tab: UUID) -> Bool { tabs.contains(tab) }

    /// Where the page goes when it comes back. `spaceWasKey`: the user was in the video's Space (Esc, the player's
    /// button). The browser window comes forward with the video's tab, so the video is back in front of them, in its
    /// tab. Otherwise (the tab closed, or the page left its full screen while the user worked in the browser window)
    /// nothing moves: the browser window keeps the tab it shows.
    public static func showsTab(afterClosing spaceWasKey: Bool) -> Bool { spaceWasKey }
}
