import AppKit

/// What scenarios read and set about closed browser windows (`cra://debug?windowsHeld=`, `closedWindows=`).
@MainActor
enum ClosedWindows {
    /// closedWindows=keep: a closed window's views stay, so `inMemory` says whether something really holds it.
    static var keepsViews = false
    /// closedWindows=hold: Cra itself holds every window closed from then on, as a leak would, to see that it stays idle.
    static var holds = false
    static var held: [NSWindow] = []

    /// Browser windows and Little Windows in memory, on screen or not. AppKit's list keeps a closed window until it is
    /// freed; the controllers' count alone missed windows that outlived their controller.
    static var inMemory: Int {
        // AppKit keeps the last event's window until the next event, and a copy in the background gets none: one that
        // means nothing, for the next readout.
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(event, atStart: false) }
        return max(ObserverBag.alive, NSApp.windows.filter { $0 is CraWindow || $0 is LittleWindow }.count)
    }
}
