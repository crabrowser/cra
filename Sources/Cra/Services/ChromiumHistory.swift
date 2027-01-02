import CraEngine
import Foundation

/// The command bar's search of the profile's whole Chromium history (#730, CraCore ChromiumHistorySearch), its
/// answers kept until the bar closes. While a query's answer loads, the previous one stays, scored against the new
/// text, so the rows don't empty and refill per letter.
///
/// A search reads the whole history, so there are as few as the typing allows (#3321): a longer query is answered from a
/// shorter one's pages when those were all there are, one typed while the query it continues is being searched waits
/// for that answer, and where a search is slow it waits for a pause in the typing.
@MainActor
final class ChromiumHistory {
    typealias Row = (entry: HistoryEntry, key: SuggestionEngine.Searchable)

    /// `whole`: the engine had no more pages than these.
    private struct Answer {
        var rows: [Row]
        var whole: Bool
    }

    /// What the bar waits for.
    private struct Ask {
        var query: String
        var profile: String
        var start: @MainActor () -> Void
        var done: @MainActor () -> Void
        var typed: Date
        var key: String { "\(profile)|\(query)" }
    }

    /// Answers by profile and query.
    private var answers: [String: Answer] = [:]
    private var last: (profile: String, rows: [Row])?
    private var pending: Ask?
    /// The search the engine is on, and the bar that asked for it. By number: the engine skips a search another overtakes
    /// and answers it with no pages, which aren't those of the same words typed again.
    private var running: (number: Int, query: String, profile: String, session: Int)?
    private var searches = 0
    private var session = 0
    private var waiting: ScheduledWork?
    private var lastScan: TimeInterval?
    private let clock: Scheduler

    init(clock: Scheduler) { self.clock = clock }

    /// The pages the engine found for `query` on `profile` that history.json doesn't suggest, or the last
    /// answer while this one loads.
    func rows(for query: String, profile: UUID?) -> [Row] {
        guard let q = ChromiumHistorySearch.query(for: query) else { return [] }
        let p = CommandBarProfileScope.key(profile)
        if let hit = answers["\(p)|\(q)"] { return hit.rows }
        guard let last, last.profile == p, pending?.key == "\(p)|\(q)" else { return [] }
        return last.rows
    }

    /// Asks the engine about `query`; `done` runs when its answer is in, to list again. `known`: the
    /// addresses the bar already suggests from history.json. An answer there is at once needs no `done`.
    func fetch(_ query: String, profile: UUID?, profilePath: String?, known: @escaping @MainActor () -> Set<String>,
               done: @escaping @MainActor () -> Void) {
        guard let q = ChromiumHistorySearch.query(for: query) else { return }
        let p = CommandBarProfileScope.key(profile)
        let key = "\(p)|\(q)"
        guard answers[key] == nil, pending?.key != key else { return }
        waiting?.cancel()
        waiting = nil
        if narrowed(q, p) {
            pending = nil
            return
        }
        pending = Ask(query: q, profile: p, start: { [weak self] in
            self?.search(q, p, profile: profile, profilePath: profilePath, known: known)
        }, done: done, typed: clock.now)
        startPending()
    }

    /// Searches for what the bar waits for, unless the search the engine is on may answer it.
    private func startPending() {
        guard let pending else { return }
        if let running, running.session == session, running.profile == pending.profile,
           ChromiumHistorySearch.narrows(running.query, to: pending.query) { return }
        let pause = ChromiumHistorySearch.pause(afterScanOf: lastScan) - clock.now.timeIntervalSince(pending.typed)
        guard pause > 0 else { return pending.start() }
        waiting = clock.after(pause) { [weak self] in
            self?.waiting = nil
            pending.start()
        }
    }

    private func search(_ q: String, _ p: String, profile: UUID?, profilePath: String?, known: @escaping @MainActor () -> Set<String>) {
        let asked = session, started = clock.now
        searches += 1
        let number = searches
        running = (number, q, p, asked)
        // An answer before the call returns is no search: the profile's history isn't open yet.
        var searched = false
        CraEngineRuntime.searchHistory(q, profilePath: profilePath, maxCount: ChromiumHistorySearch.maxResults) { [weak self] found in
            MainActor.assumeIsolated {
                // A search overtaken by another, or of a bar that has closed since, is dropped.
                guard let self, self.running?.number == number else { return }
                self.running = nil
                self.lastScan = self.clock.now.timeIntervalSince(started)
                guard asked == self.session, let pending = self.pending else { return }
                let pages = found.compactMap { ChromiumHistorySearch.Page(row: $0) }
                let entries = ChromiumHistorySearch.entries(pages, known: known(), profile: profile)
                let keys = SuggestionEngine.searchables(entries.map { ($0.title, $0.url) })
                let rows = Array(zip(entries, keys)).map { Row(entry: $0.0, key: $0.1) }
                self.answers["\(p)|\(q)"] = Answer(rows: rows, whole: searched && found.count < ChromiumHistorySearch.maxResults)
                self.last = (p, rows)
                if pending.key == "\(p)|\(q)" || self.narrowed(pending.query, pending.profile) {
                    self.pending = nil
                } else {
                    self.startPending()
                }
                pending.done()
            }
        }
        searched = true
    }

    /// Answers `q` from the longest query it continues whose pages are all there are.
    private func narrowed(_ q: String, _ p: String) -> Bool {
        var shorter = q
        while shorter.count > ChromiumHistorySearch.minimumLength {
            shorter.removeLast()
            guard let answer = answers["\(p)|\(shorter)"], ChromiumHistorySearch.narrows(shorter, to: q) else { continue }
            guard answer.whole else { return false }
            let rows = answer.rows.filter { ChromiumHistorySearch.matches(q, title: $0.entry.title, url: $0.entry.url) }
            answers["\(p)|\(q)"] = Answer(rows: rows, whole: true)
            last = (p, rows)
            return true
        }
        return false
    }

    /// A page deleted from the bar (#779): it leaves the answers already in, so the rows don't bring it back
    /// before the next search. That search runs after the delete on the history thread, so it doesn't find it.
    func forget(_ url: String) {
        answers = answers.mapValues { Answer(rows: $0.rows.filter { $0.entry.url != url }, whole: $0.whole) }
        if let last { self.last = (last.profile, last.rows.filter { $0.entry.url != url }) }
    }

    /// The command bar opened or closed: history may have grown since.
    func reset() {
        session += 1
        waiting?.cancel()
        waiting = nil
        answers = [:]
        last = nil
        pending = nil
    }
}
