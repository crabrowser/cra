import Foundation

/// Whether a space's tab list builds its rows now. One nobody sees waits and catches up as it comes into sight; one that
/// is on its way out never does.
public enum SidebarListBuild {
    public struct State: Equatable, Sendable {
        /// Its space's page is the one shown, or passes by in a swipe.
        public var pageShown: Bool
        /// It or a view around it is hidden.
        public var hidden: Bool
        /// Whether its window is on screen; nil while it is in none.
        public var windowVisible: Bool?
        /// It was built before.
        public var built: Bool
        /// It was in a window and was taken out, as a removed column's list is.
        public var leftWindow: Bool
        /// Its browser window closed for good.
        public var windowClosed: Bool

        public init(pageShown: Bool, hidden: Bool, windowVisible: Bool?, built: Bool, leftWindow: Bool, windowClosed: Bool) {
            self.pageShown = pageShown
            self.hidden = hidden
            self.windowVisible = windowVisible
            self.built = built
            self.leftWindow = leftWindow
            self.windowClosed = windowClosed
        }
    }

    public static func now(_ s: State) -> Bool {
        guard !s.windowClosed, s.pageShown, !s.hidden else { return false }
        // A new column builds once before it is put in its window, so its first frame has rows.
        return s.windowVisible ?? (!s.built && !s.leftWindow)
    }
}
