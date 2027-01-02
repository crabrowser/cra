import Testing
@testable import CraCore

/// Columns on their way out and lists in closed windows build nothing (#3318).
struct SidebarListBuildTests {
    private func state(pageShown: Bool = true, hidden: Bool = false, windowVisible: Bool? = true, built: Bool = true,
                       leftWindow: Bool = false, windowClosed: Bool = false) -> SidebarListBuild.State {
        .init(pageShown: pageShown, hidden: hidden, windowVisible: windowVisible, built: built, leftWindow: leftWindow,
              windowClosed: windowClosed)
    }

    @Test func aListInSightBuilds() {
        #expect(SidebarListBuild.now(state()))
        #expect(!SidebarListBuild.now(state(windowVisible: false)))
        #expect(!SidebarListBuild.now(state(pageShown: false)))
        #expect(!SidebarListBuild.now(state(hidden: true)))
    }

    @Test func aNewColumnBuildsOnceBeforeItsWindow() {
        #expect(SidebarListBuild.now(state(windowVisible: nil, built: false)))
        #expect(!SidebarListBuild.now(state(windowVisible: nil, built: true)))
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/3318")) func aColumnBeingRemovedNeverBuilds() {
        #expect(!SidebarListBuild.now(state(windowVisible: nil, built: false, leftWindow: true)))
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/3318")) func aClosedWindowsListNeverBuilds() {
        #expect(!SidebarListBuild.now(state(windowClosed: true)))
        #expect(!SidebarListBuild.now(state(windowVisible: nil, built: false, windowClosed: true)))
    }
}
