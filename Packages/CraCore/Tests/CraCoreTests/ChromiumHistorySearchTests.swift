import CraCore
import Foundation
import Testing

/// ⌘T searches the profile's whole Chromium history, not only history.json's newest 5,000 pages (#730).
struct ChromiumHistorySearchTests {
    let work = UUID(uuidString: "B0000000-0000-0000-0000-000000000001")!

    /// The bridge's rows become visited-page entries of the bar's profile: web pages only, each once,
    /// and none that history.json already suggests (its row keeps what Cra recorded). A page Chromium
    /// counted no visits for still counts one, as it was visited.
    @Test(.bug("https://github.com/crabrowser/cra/issues/730"))
    func enginePagesHistoryJSONDoesntHaveBecomeRows() throws {
        let rows: [[String: Any]] = [
            ["url": "https://deep.example.com/old", "title": "Haystack deep page", "visitCount": 7, "typedCount": 0, "lastVisit": 1_700_000_000.0],
            ["url": "https://known.example.com/", "title": "Known", "visitCount": 3, "typedCount": 1, "lastVisit": 1_760_000_000.0],
            ["url": "chrome://history/", "title": "History", "visitCount": 1, "typedCount": 0, "lastVisit": 1_760_000_000.0],
            ["url": "file:///Users/me/notes.html", "title": "Notes", "visitCount": 1, "typedCount": 0, "lastVisit": 1_760_000_000.0],
            ["url": "http://plain.example.com/", "title": "", "visitCount": 0, "typedCount": 0, "lastVisit": 1_750_000_000.0],
            ["url": "https://deep.example.com/old", "title": "Again", "visitCount": 1, "typedCount": 0, "lastVisit": 1_600_000_000.0],
            ["title": "No address"],
        ]
        let pages = rows.compactMap(ChromiumHistorySearch.Page.init(row:))
        #expect(pages.count == 6)
        let entries = ChromiumHistorySearch.entries(pages, known: ["https://known.example.com/"], profile: work)
        #expect(entries.map(\.url) == ["https://deep.example.com/old", "http://plain.example.com/"])
        let deep = try #require(entries.first)
        #expect(deep.title == "Haystack deep page")
        #expect(deep.visitCount == 7)
        #expect(deep.lastVisit == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(deep.profiles == [work.uuidString])
        #expect(CommandBarProfileScope.suggests(deep, on: work) && !CommandBarProfileScope.suggests(deep, on: nil))
        #expect(entries[1].visitCount == 1)
        #expect(ChromiumHistorySearch.entries(pages, known: [], profile: nil).first?.profiles == ["default"])
    }

    /// Asked from the second letter, trimmed and lowercased (Chromium's search ignores case anyway).
    @Test(.bug("https://github.com/crabrowser/cra/issues/730"))
    func askedFromTheSecondLetter() {
        #expect(ChromiumHistorySearch.query(for: "") == nil)
        #expect(ChromiumHistorySearch.query(for: " h ") == nil)
        #expect(ChromiumHistorySearch.query(for: "Ha") == "ha")
        #expect(ChromiumHistorySearch.query(for: "  Haystack Deep ") == "haystack deep")
        #expect(ChromiumHistorySearch.maxResults >= 100)
    }

    /// A longer query's pages are among a shorter one's when it only adds letters or words.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3321"))
    func aLongerQueryNarrowsAShorterOne() {
        #expect(ChromiumHistorySearch.narrows("ta", to: "task"))
        #expect(ChromiumHistorySearch.narrows("task", to: "task board 2"))
        #expect(!ChromiumHistorySearch.narrows("task", to: "ta"))
        #expect(!ChromiumHistorySearch.narrows("ask", to: "task"))
        #expect(!ChromiumHistorySearch.narrows("t", to: "task"))
        #expect(!ChromiumHistorySearch.narrows("\"ta", to: "\"task"))
        #expect(!ChromiumHistorySearch.narrows("git", to: "git.example"))
        #expect(!ChromiumHistorySearch.narrows("日本", to: "日本語"))
    }

    /// Every typed word starts a word of the title or the address, in either case, %20 read as a space.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3321"))
    func aPageMatchesByTheStartsOfItsWords() {
        #expect(ChromiumHistorySearch.matches("ta bo", title: "Task Board", url: "https://example.com/"))
        #expect(ChromiumHistorySearch.matches("task exam", title: "Task", url: "https://example.com/"))
        #expect(ChromiumHistorySearch.matches("board", title: "", url: "https://example.com/my%20board"))
        #expect(!ChromiumHistorySearch.matches("ask", title: "Task", url: "https://example.com/"))
        #expect(!ChromiumHistorySearch.matches("task x", title: "Task", url: "https://example.com/"))
    }

    /// A title in two scripts without a space between them, and an accent written as a mark of its own.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3321"))
    func aWordStartsWhereAnotherScriptEnds() {
        #expect(ChromiumHistorySearch.matches("tower", title: "東京Tower", url: "https://example.com/"))
        #expect(ChromiumHistorySearch.matches("youtube", title: "動画をYouTubeで見る", url: "https://example.com/"))
        #expect(ChromiumHistorySearch.matches("github", title: "개발github", url: "https://example.com/"))
        #expect(ChromiumHistorySearch.matches("cafe", title: "Cafe\u{301} menu", url: "https://example.com/"))
        #expect(!ChromiumHistorySearch.matches("ower", title: "東京Tower", url: "https://example.com/"))
    }

    /// A short history is searched at every letter, as before; a long one once the typing pauses.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3321"))
    func aSlowSearchWaitsForAPause() {
        #expect(ChromiumHistorySearch.pause(afterScanOf: nil) == 0)
        #expect(ChromiumHistorySearch.pause(afterScanOf: 0.05) == 0)
        #expect(ChromiumHistorySearch.pause(afterScanOf: 0.7) == ChromiumHistorySearch.typingPause)
    }
}
