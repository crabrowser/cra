import AppKit
import AuthenticationServices
import CraEngine

/// A sign-in another app waits for, as Cra answers it: macOS's own request, or a scenario's stand-in.
@MainActor
protocol AppSignInRequest {
    var id: UUID { get }
    var details: AppSignIn.Request { get }
    func complete(with url: URL)
    func cancel()
}

/// One sign-in: answered once, with the page's answer or a cancel, whichever comes first. The app waits until then.
@MainActor
final class AppSignInSession {
    let request: any AppSignInRequest
    private(set) var isAnswered = false

    init(_ request: any AppSignInRequest) { self.request = request }

    func complete(with url: URL) {
        guard !isAnswered else { return }
        isAnswered = true
        request.complete(with: url)
    }

    func cancel(_ why: String) {
        guard !isAnswered else { return }
        isAnswered = true
        CraLog.note("app sign-in: cancelled, \(why)")
        request.cancel()
    }
}

/// Other apps' sign-ins with Cra as the default browser (#3330; the rules are CraCore's AppSignIn). Each opens in a Little
/// Window of its own (`LittleWindowController.signIn`), which closes once its page goes to the app's address; closing it
/// first cancels the sign-in. The address goes to macOS, which gives it to the app that asked and no other.
@MainActor
final class AppSignIns: NSObject {
    static let shared = AppSignIns()

    private weak var app: AppDelegate?
    /// Came before Cra was up: macOS can start Cra for a sign-in.
    private var waiting: [AppSignInSession] = []
    private var isUp = false

    /// A scenario's Cra has the installed Cra's bundle identifier, so a sign-in meant for that one must not come here.
    func install(app: AppDelegate) {
        self.app = app
        guard !TestCopyLinks.isTestCopy else { return }
        ASWebAuthenticationSessionWebBrowserSessionManager.shared.sessionHandler = self
    }

    var hasWaiting: Bool { !waiting.isEmpty }

    func cameUp() {
        isUp = true
        let sessions = waiting
        waiting = []
        for s in sessions { open(s) }
    }

    func begin(_ request: any AppSignInRequest) {
        let session = AppSignInSession(request)
        if case .decline(let reason) = AppSignIn.decision(for: request.details) {
            return session.cancel("Cra doesn't take this kind (\(reason.rawValue))")
        }
        guard !self.request(request.id) else { return }
        if isUp { open(session) } else { waiting.append(session) }
    }

    /// macOS's word that the app no longer waits.
    func cancel(_ id: UUID) {
        if let i = waiting.firstIndex(where: { $0.request.id == id }) {
            return waiting.remove(at: i).cancel("by the app")
        }
        guard let window = window(where: { $0.request.id == id }) else { return }
        window.signIn?.cancel("by the app")
        window.closeWindow()
    }

    /// Cra quits: no app is left waiting.
    func cancelAll() {
        for s in waiting { s.cancel("Cra quits") }
        waiting = []
        for w in app?.littleWindows ?? [] { w.signIn?.cancel("Cra quits") }
    }

    /// `browser`'s page goes to `url`, another app's address: whether it is the answer its sign-in waits for, which is then
    /// taken here and opens nothing. Needs no click: a site sends the answer as a redirect.
    func takes(_ url: String, from browser: CraBrowser) -> Bool {
        guard let window = app?.littleWindows.first(where: { $0.signIn != nil && $0.browser === browser }), let session = window.signIn,
              AppSignIn.isAnswer(url, callbackScheme: session.request.details.callbackScheme),
              let answer = SerializedURL.parse(url) else { return false }
        // The page may send it twice before the window is gone.
        guard !session.isAnswered else { return true }
        CraLog.note("app sign-in: \(CraLog.host(browser.currentURL)) answers, the window closes")
        session.complete(with: answer)
        // Not from inside the page's own navigation.
        DispatchQueue.main.async { window.closeWindow() }
        return true
    }

    private func open(_ session: AppSignInSession) {
        guard let app else { return session.cancel("Cra isn't up") }
        CraLog.note("app sign-in: opens \(CraLog.host(session.request.details.url))")
        app.openExternalURL(session.request.details.url, signIn: session)
    }

    private func request(_ id: UUID) -> Bool {
        waiting.contains { $0.request.id == id } || window(where: { $0.request.id == id }) != nil
    }

    private func window(where matches: (AppSignInSession) -> Bool) -> LittleWindowController? {
        app?.littleWindows.first { $0.signIn.map(matches) ?? false }
    }
}

extension AppSignIns: ASWebAuthenticationSessionWebBrowserSessionHandling {
    // macOS calls both on a thread of its own.
    nonisolated func begin(_ request: ASWebAuthenticationSessionRequest!) {
        nonisolated(unsafe) let request = request
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let request else { return }
                self.begin(SystemAppSignIn(request: request))
            }
        }
    }

    nonisolated func cancel(_ request: ASWebAuthenticationSessionRequest!) {
        guard let id = request?.uuid else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.cancel(id) } }
    }
}

private struct SystemAppSignIn: AppSignInRequest {
    let request: ASWebAuthenticationSessionRequest

    var id: UUID { request.uuid }

    var details: AppSignIn.Request {
        // The scheme is there for a custom-scheme callback on every macOS, and nil for the other kinds of 14.4 and later.
        let scheme = request.callbackURLScheme
        var other = false, headers = false
        if #available(macOS 14.4, *) {
            other = request.callback != nil && scheme == nil
            headers = request.additionalHeaderFields?.isEmpty == false
        }
        return .init(url: request.url.absoluteString, callbackScheme: scheme, wantsOtherCallback: other,
                     isPrivate: request.shouldUseEphemeralSession, hasHeaders: headers)
    }

    func complete(with url: URL) { request.complete(withCallbackURL: url) }

    func cancel() {
        request.cancelWithError(NSError(domain: ASWebAuthenticationSessionErrorDomain,
                                        code: ASWebAuthenticationSessionError.canceledLogin.rawValue))
    }
}

/// `cra://debug?appSignIn=<url>&callback=<scheme>[&private=1]`: a sign-in as macOS hands it over, whose answer is a log line.
struct DebugAppSignIn: AppSignInRequest {
    let id: UUID
    let details: AppSignIn.Request

    func complete(with url: URL) { CraLog.note("app sign-in: the app got \(url.absoluteString)") }
    func cancel() { CraLog.note("app sign-in: the app got a cancel") }
}
