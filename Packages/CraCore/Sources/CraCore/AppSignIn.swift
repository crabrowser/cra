import Foundation

/// Another app's sign-in that macOS gives the default browser (ASWebAuthenticationSession, GitHub #3330): a page to sign in
/// on, and the scheme whose address, once the page goes there, is the answer for the app that asked.
/// Arc never took these, so macOS opened Safari (Arc 1.178's Info.plist has no
/// ASWebAuthenticationSessionWebBrowserSupportCapabilities). Chrome and Dia take them (chrome/browser/mac/auth_session_request.mm).
public enum AppSignIn {
    /// What macOS says about a sign-in.
    public struct Request: Equatable, Sendable {
        public let url: String
        /// The app's own scheme ("expo-orbit"); nil when the app gave none, or wants a web address instead.
        public let callbackScheme: String?
        /// The answer is a web address, or something newer than a scheme.
        public let wantsOtherCallback: Bool
        /// The app asked for a browser without the person's sign-ins.
        public let isPrivate: Bool
        /// The app wants headers of its own sent with the first page.
        public let hasHeaders: Bool

        public init(url: String, callbackScheme: String?, wantsOtherCallback: Bool = false, isPrivate: Bool = false, hasHeaders: Bool = false) {
            self.url = url
            self.callbackScheme = callbackScheme
            self.wantsOtherCallback = wantsOtherCallback
            self.isPrivate = isPrivate
            self.hasHeaders = hasHeaders
        }
    }

    public enum Decision: Equatable, Sendable {
        case open
        /// macOS is told no at once, or the app would wait for good.
        case decline(Reason)
    }

    public enum Reason: String, Sendable {
        case notAWebPage = "not a web page"
        case privateSession = "private"
        case webAddressCallback = "answers on a web address"
        case headers = "has headers of its own"
        case scheme = "a scheme no app owns"
    }

    /// Cra's Info.plist says it takes the ordinary kind only (IsSupported alone), and macOS gives Safari the others: a private
    /// sign-in, one that answers on a web address, one with headers (its own check, called with Cra's key on macOS 26.7.5). One
    /// that comes all the same is declined, never opened as something it isn't: a private one with the person's sign-ins.
    public static func decision(for request: Request) -> Decision {
        guard let scheme = scheme(of: request.url), scheme == "http" || scheme == "https" else { return .decline(.notAWebPage) }
        if request.isPrivate { return .decline(.privateSession) }
        if request.wantsOtherCallback { return .decline(.webAddressCallback) }
        if request.hasHeaders { return .decline(.headers) }
        if let callback = request.callbackScheme, !canAnswer(callback) { return .decline(.scheme) }
        return .open
    }

    /// Whether the sign-in's page going to `url` is the answer: the scheme the app named, whatever its case.
    public static func isAnswer(_ url: String, callbackScheme: String?) -> Bool {
        guard let callbackScheme, canAnswer(callbackScheme) else { return false }
        return scheme(of: url) == callbackScheme.lowercased()
    }

    /// A scheme the page can only leave for an app. One the engine loads itself (https, file, javascript) or Cra's own
    /// never comes out as another app's address.
    private static func canAnswer(_ callbackScheme: String) -> Bool {
        guard let scheme = scheme(of: callbackScheme + ":"), scheme.count == callbackScheme.count else { return false }
        return !AppLinks.pageSchemes.contains(scheme) && scheme != "cra"
    }

    /// RFC 3986: a letter, then letters, digits, + - . up to the first colon.
    private static func scheme(of url: String) -> String? {
        guard let colon = url.firstIndex(of: ":") else { return nil }
        let scheme = url[..<colon].lowercased()
        guard let first = scheme.first, first.isASCII, first.isLetter,
              scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }) else { return nil }
        return scheme
    }
}
