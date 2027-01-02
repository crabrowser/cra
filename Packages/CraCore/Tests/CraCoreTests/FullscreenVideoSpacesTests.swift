import CoreGraphics
import CraCore
import Foundation
import Testing

/// Settings ▸ Advanced ▸ "Full-screen videos in their own Space" (Discord #ideas, 9 Dec 2026, not in Arc).
struct FullscreenVideoSpacesTests {
    private let video = UUID(), other = UUID()

    @Test func offTheWindowGoesFullScreenAsInArc() {
        var s = FullscreenVideoSpaces()
        #expect(s.page(video, fullscreen: true, setting: false, movable: true, closing: false) == .window)
        #expect(!s.contains(video))
        #expect(s.page(video, fullscreen: false, setting: false, movable: true, closing: false) == .window)
    }

    @Test func onTheVideoGetsItsOwnSpaceAndComesBack() {
        var s = FullscreenVideoSpaces()
        #expect(s.page(video, fullscreen: true, setting: true, movable: true, closing: false) == .open)
        #expect(s.contains(video))
        // Chromium can say it again (a resize, a second requestFullscreen on the same page): one Space.
        #expect(s.page(video, fullscreen: true, setting: true, movable: true, closing: false) == .stay)
        // Esc or the player's button.
        #expect(s.page(video, fullscreen: false, setting: true, movable: true, closing: false) == .close)
        #expect(!s.contains(video))
        #expect(s.page(video, fullscreen: false, setting: true, movable: true, closing: false) == .window,
                "a page already home leaves nothing more to close")
    }

    @Test func turnedOffWhileAVideoIsAwayItStillComesHome() {
        var s = FullscreenVideoSpaces()
        _ = s.page(video, fullscreen: true, setting: true, movable: true, closing: false)
        #expect(s.page(video, fullscreen: false, setting: false, movable: true, closing: false) == .close)
    }

    @Test func aPageCraCannotMoveTakesTheWindow() {
        // A Safari-engine page (WebKit's own full-screen window) or a Chrome-style page window.
        var s = FullscreenVideoSpaces()
        #expect(s.page(video, fullscreen: true, setting: true, movable: false, closing: false) == .window)
        #expect(!s.contains(video))
    }

    @Test func aClosingWindowOpensNoSpace() {
        var s = FullscreenVideoSpaces()
        #expect(s.page(video, fullscreen: true, setting: true, movable: true, closing: true) == .window)
    }

    @Test func eachVideoHasASpaceOfItsOwn() {
        var s = FullscreenVideoSpaces()
        #expect(s.page(video, fullscreen: true, setting: true, movable: true, closing: false) == .open)
        #expect(s.page(other, fullscreen: true, setting: true, movable: true, closing: false) == .open)
        #expect(s.tabs == [video, other])
        #expect(s.page(other, fullscreen: false, setting: true, movable: true, closing: false) == .close)
        #expect(s.tabs == [video])
    }

    @Test func leavingTheSpaceAnotherWayTakesThePageOutOnce() {
        // The Space's green button, ⌃⌘F or Mission Control: the page leaves its full screen too.
        var s = FullscreenVideoSpaces()
        _ = s.page(video, fullscreen: true, setting: true, movable: true, closing: false)
        let first = s.spaceLeft(video), second = s.spaceLeft(video)
        #expect(first)
        #expect(!second, "the window closing after it says nothing more")
        // Chromium's word that the page left comes after: nothing left to close.
        #expect(s.page(video, fullscreen: false, setting: true, movable: true, closing: false) == .window)
    }

    @Test func aTabLeftKeepsItsVideoInItsSpace() {
        var s = FullscreenVideoSpaces()
        _ = s.page(video, fullscreen: true, setting: true, movable: true, closing: false)
        #expect(s.keepsPage(whenLeaving: video))
        #expect(!s.keepsPage(whenLeaving: other), "a page full screen in the window still leaves it with its tab (#636)")
    }

    @Test func aVideoWhoseTabIsClosingWaitsInItsSpace() {
        // ⌘W: Chrome takes the page out of its full screen before the tab is gone, or before it asks "Leave site?".
        var s = FullscreenVideoSpaces()
        _ = s.page(video, fullscreen: true, setting: true, movable: true, closing: false)
        #expect(s.page(video, fullscreen: false, setting: true, movable: true, closing: false, tabCloses: true) == .stay)
        #expect(s.contains(video))
        #expect(s.page(video, fullscreen: false, setting: true, movable: true, closing: false) == .close, "it went, or it stays")
        #expect(s.page(other, fullscreen: false, setting: true, movable: true, closing: false, tabCloses: true) == .window,
                "a page full screen in the browser window gives the window back at once")
    }

    @Test func theTabComesForwardOnlyWhenTheUserWasInTheSpace() {
        #expect(FullscreenVideoSpaces.showsTab(afterClosing: true))
        #expect(!FullscreenVideoSpaces.showsTab(afterClosing: false))
    }

    // MARK: "Full-screen videos without the animation"

    @Test func theSwitchesPickWhereAFullScreenVideoGoes() {
        #expect(FullscreenVideoSpaces.mode(ownSpace: false, instant: false, windowFullscreen: false) == .browserWindow, "as in Arc")
        #expect(FullscreenVideoSpaces.mode(ownSpace: true, instant: false, windowFullscreen: false) == .ownSpace)
        #expect(FullscreenVideoSpaces.mode(ownSpace: false, instant: true, windowFullscreen: false) == .instant)
        #expect(FullscreenVideoSpaces.mode(ownSpace: true, instant: true, windowFullscreen: false) == .ownSpace, "two Macs' settings merged")
    }

    @Test func aWindowAlreadyFullScreenKeepsItsVideo() {
        #expect(FullscreenVideoSpaces.mode(ownSpace: false, instant: true, windowFullscreen: true) == .browserWindow,
                "the page fills it at once as it is")
        #expect(FullscreenVideoSpaces.mode(ownSpace: true, instant: false, windowFullscreen: true) == .ownSpace)
    }

    @Test func aCoveringVideoYieldsOnlyOnItsOwnScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        #expect(FullscreenVideoSpaces.coveringVideoYields(screen: screen, pointer: CGPoint(x: 900, y: 500)), "⌘Tab over the video")
        #expect(!FullscreenVideoSpaces.coveringVideoYields(screen: screen, pointer: CGPoint(x: 2500, y: 500)), "a click on another screen")
    }

    @Test func eachSwitchTurnsTheOtherOff() {
        var s = AppSettings()
        s.setFullscreenVideosOwnSpace(true)
        s.setFullscreenVideosInstant(true)
        #expect(s.fullscreenVideosInstant && !s.fullscreenVideosOwnSpace)
        s.setFullscreenVideosOwnSpace(true)
        #expect(s.fullscreenVideosOwnSpace && !s.fullscreenVideosInstant)
        s.setFullscreenVideosInstant(false)
        #expect(s.fullscreenVideosOwnSpace, "turning one off leaves the other alone")
        s.setFullscreenVideosOwnSpace(false)
        #expect(!s.fullscreenVideosOwnSpace && !s.fullscreenVideosInstant)
    }

    @Test func theAnimationStaysUntilItIsTurnedOff() throws {
        #expect(!AppSettings().fullscreenVideosInstant)
        #expect(try !JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).fullscreenVideosInstant, "an older settings file keeps Arc's way")
        var on = AppSettings()
        on.setFullscreenVideosInstant(true)
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(on)).fullscreenVideosInstant)
        #expect(UsageStats.reportedSettings.contains("fullscreenVideosInstant"))
    }
}
