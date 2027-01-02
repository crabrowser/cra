import Foundation

/// ⌘T finds every page the profile has visited, as Arc's command bar does (#730). Arc keeps no history
/// of its own: it asks the space's profile's Chromium history (ArcCore's `searchHistory:` with a text,
/// a maximum and a matching algorithm). Cra's bar searched only history.json, which keeps the newest
/// 5,000 pages, so most of a long history never came up. Now each keystroke also asks the profile's
/// Chromium history (CraEngineRuntime.searchHistory), and the pages history.json doesn't have are ranked
/// with its rows. The engine keeps that history whole: it no longer deletes visits after 90 days
/// (engine/chromium/patches/cra-history-no-expiry.patch).
public enum ChromiumHistorySearch {
    /// Pages per search, the most recently visited first. The bar shows five rows; the rest let an
    /// often-visited older page outrank newer ones that match as well.
    public static let maxResults = 200
    /// Searched from the second letter: one letter starts a word in nearly every page.
    public static let minimumLength = 2

    /// What to ask Chromium's history for the typed text, nil for nothing.
    public static func query(for typed: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return text.count >= minimumLength ? text : nil
    }

    /// A search reads every address the profile has visited, whatever it finds: 0.7 s of a core at 144,000 pages
    /// (measured 2 Jan 2027, docs/speed.md). From this long on, the next one waits for a pause in the typing.
    public static let slowScan: TimeInterval = 0.15
    /// That pause: longer than the gap between two letters of someone typing.
    public static let typingPause: TimeInterval = 0.25

    /// How long a search waits for the next letter, given how long the last one took (nil: none yet).
    public static func pause(afterScanOf last: TimeInterval?) -> TimeInterval {
        (last ?? 0) >= slowScan ? typingPause : 0
    }

    /// Whether every page `longer` finds is among those `shorter` found, so a whole answer to `shorter` already has
    /// them: letters added to the last word, or words after it. Chromium finds the pages with a word starting with
    /// each typed one. Plain letters, digits and spaces only: quotes search a phrase, and other scripts and signs are
    /// split into words in ways that can change with the next letter.
    public static func narrows(_ shorter: String, to longer: String) -> Bool {
        func plain(_ text: String) -> Bool { text.utf8.allSatisfy { $0 == 32 || (48...57).contains($0) || (97...122).contains($0) } }
        return shorter.count >= minimumLength && longer.hasPrefix(shorter) && plain(longer)
    }

    /// Whether the page has a word starting with each word of `query` (one `narrows` takes), in its title or address. A
    /// word also starts where another script ends, as it does for Chromium: "tower" finds 東京tower.
    public static func matches(_ query: String, title: String, url: String) -> Bool {
        let words = "\(title) \(url.removingPercentEncoding ?? url)".lowercased().utf8
            .split { !((48...57).contains($0) || (97...122).contains($0)) }
        return query.utf8.split(separator: 32).allSatisfy { typed in words.contains { $0.starts(with: typed) } }
    }

    /// One page of the engine's answer.
    public struct Page: Equatable {
        public let url: String
        public let title: String
        public let visitCount: Int
        public let lastVisit: Date

        public init(url: String, title: String, visitCount: Int, lastVisit: Date) {
            self.url = url
            self.title = title
            self.visitCount = visitCount
            self.lastVisit = lastVisit
        }

        /// A row as the bridge hands it over: url, title, visitCount, lastVisit (seconds since 1970).
        public init?(row: [String: Any]) {
            guard let url = row["url"] as? String, !url.isEmpty else { return nil }
            self.url = url
            title = row["title"] as? String ?? ""
            visitCount = (row["visitCount"] as? NSNumber)?.intValue ?? 0
            lastVisit = Date(timeIntervalSince1970: (row["lastVisit"] as? NSNumber)?.doubleValue ?? 0)
        }
    }

    /// The visited-page rows the engine adds: its web pages that the bar's own history (`known`, the
    /// addresses history.json suggests in this bar) doesn't list, as entries of `profile`. One that
    /// history.json has keeps its row there, with what Cra recorded about it.
    public static func entries(_ pages: [Page], known: Set<String>, profile: UUID?) -> [HistoryEntry] {
        var seen = known
        var out: [HistoryEntry] = []
        for page in pages where page.url.hasPrefix("http://") || page.url.hasPrefix("https://") {
            guard seen.insert(page.url).inserted else { continue }
            var entry = HistoryEntry(url: page.url, title: page.title, lastVisit: page.lastVisit, visitCount: max(page.visitCount, 1))
            entry.visited(in: profile)
            out.append(entry)
        }
        return out
    }
}
