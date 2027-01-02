import AppKit
import AuthenticationServices

// An app that signs in through macOS. Args: <url> <scheme> [ephemeral|cancel]. Prints what macOS gives back.
final class Asker: NSObject, NSApplicationDelegate, ASWebAuthenticationPresentationContextProviding {
    var session: ASWebAuthenticationSession?
    var window: NSWindow!
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }
    func say(_ s: String) { FileHandle.standardOutput.write((s + "\n").data(using: .utf8)!) }
    func applicationDidFinishLaunching(_ n: Notification) {
        let a = CommandLine.arguments
        window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Asker"; window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        say("default browser: \(NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)?.path ?? "none")")
        let s = ASWebAuthenticationSession(url: URL(string: a[1])!, callbackURLScheme: a[2]) { url, error in
            self.say("RESULT \(url?.absoluteString ?? "no address") \((error as NSError?).map { "\($0.domain) \($0.code)" } ?? "no error")")
            NSApp.terminate(nil)
        }
        s.presentationContextProvider = self
        s.prefersEphemeralWebBrowserSession = a.dropFirst(3).first == "ephemeral"
        session = s
        say("started: \(s.start())")
        if a.dropFirst(3).first == "cancel" { DispatchQueue.main.asyncAfter(deadline: .now() + 14) { self.say("app cancels"); s.cancel(); DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) } } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { self.say("RESULT timeout"); exit(3) }
    }
}
let d = Asker()
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.delegate = d
NSApplication.shared.run()
