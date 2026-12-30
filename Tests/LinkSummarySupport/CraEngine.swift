import Foundation

// One injected response per hop for redirect and request-context tests.
public enum CraEngineRuntime {
    public nonisolated(unsafe) static var answer: (String) -> (Int, String, String, String) = { (0, $0, "", "") }
    public nonisolated(unsafe) static var requests: [(url: String, accept: String?, profile: String?)] = []

    public static func fetchPluginURL(_ url: String, headers: [String: String]?, profilePath: String?,
                                      completion: @escaping (Int, String, String, String) -> Void) {
        requests.append((url, headers?["Accept"], profilePath))
        let (status, finalURL, mime, body) = answer(url)
        DispatchQueue.main.async { completion(status, finalURL, mime, body) }
    }
}
