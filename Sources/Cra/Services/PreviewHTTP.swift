import CFNetwork
import Foundation
import CraPreview

/// Per-hop socket filtering lives in CraPreview. No page cookies or credentials are sent.
enum PreviewHTTP {
    struct Reply: Sendable {
        let status: Int
        let location: String
        let mime: String
        let body: Data
    }

    private static let workers: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 4
        return queue
    }()

    // A proxy would resolve the destination outside our socket check. Skip the
    // preview when the system specifies one instead of bypassing that policy.
    private static func connectsDirectly(_ url: URL) -> Bool {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue(),
              let proxies = CFNetworkCopyProxiesForURL(url as CFURL, settings).takeRetainedValue() as? [[String: Any]],
              !proxies.isEmpty else { return false }
        return proxies.allSatisfy { $0[kCFProxyTypeKey as String] as? String == kCFProxyTypeNone as String }
    }

    static func get(_ url: URL, limit: Int, timeout: TimeInterval) async -> Reply? {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        guard !Task.isCancelled else { return nil }
        return await withCheckedContinuation { continuation in
            workers.addOperation {
                guard connectsDirectly(url) else { continuation.resume(returning: nil); return }
                let ms = Int((deadline - ProcessInfo.processInfo.systemUptime) * 1000)
                guard ms > 0 else { continuation.resume(returning: nil); return }
                let result = CraPreviewGet(url.absoluteString, limit, ms)
                defer { CraPreviewFree(result) }
                guard result.status > 0 else { continuation.resume(returning: nil); return }
                let reply = Reply(status: result.status, location: result.location.map { String(cString: $0) } ?? "",
                                  mime: result.mime.map { String(cString: $0).lowercased() } ?? "",
                                  body: result.bytes.map { Data(bytes: $0, count: result.count) } ?? Data())
                continuation.resume(returning: reply)
            }
        }
    }

    static func load(_ raw: String, image: Bool, limit: Int, timeout: TimeInterval, httpsOnly: Bool) async -> (URL, Data)? {
        guard var url = LinkSummaryFetchPolicy.target(raw, httpsOnly: httpsOnly) else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var remaining = limit, visited = Set<URL>()
        while visited.count <= LinkSummaryFetchPolicy.maximumRedirects, visited.insert(url).inserted, remaining > 0 {
            guard let reply = await get(url, limit: remaining, timeout: deadline - ProcessInfo.processInfo.systemUptime),
                  !Task.isCancelled else { return nil }
            remaining -= reply.body.count
            if [301, 302, 303, 307, 308].contains(reply.status) {
                guard !reply.location.isEmpty,
                      let next = LinkSummaryFetchPolicy.target(reply.location, relativeTo: url, httpsOnly: httpsOnly) else { return nil }
                url = next
                continue
            }
            let mime = reply.mime.components(separatedBy: ";")[0].trimmingCharacters(in: .whitespaces)
            guard (200..<300).contains(reply.status), !reply.body.isEmpty,
                  image ? mime.hasPrefix("image/") : ["text/html", "application/xhtml+xml"].contains(mime) else { return nil }
            return (url, reply.body)
        }
        return nil
    }
}
