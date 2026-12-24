//
//  UniComicsClient.swift
//  waywatch
//
//  UniComics: translated comics. The site has no API, so everything is read from its pages.
//  Its robots.txt closes the search and the covers to machines. So titles are looked for in
//  the map of the site, and they come without pictures
//
import Foundation

final class UniComicsClient: ChapterSource {

    static let shared = UniComicsClient()

    private static let site = URL(string: "https://unicomics.ru/")!

    private let guest = Guest(name: "Mozilla/5.0 (compatible; personal reader)")
    private var turn = Turn(every: .seconds(1))
    private var imageTurn = Turn(every: .seconds(1))
    /// The server with the pictures asks machines for ten seconds between requests, see its robots.txt.
    /// A download is a machine, and somebody who reads turns the pages at their own pace
    private var downloadTurn = Turn(every: .seconds(10))

    // MARK: - Titles

    func search(_ query: String) async throws -> [SiteTitle] {
        try await UniComicsPage.rank(titles(), for: query)
    }

    /// The lists have only names; the publisher and the year are on the page of the title
    func details(of title: SiteTitle) async throws -> SiteTitle {
        if let known = known[title.slug] { return known }
        let (publisher, year) = try await UniComicsPage.facts(in: load("comics/series/\(title.slug)"))
        var full = title
        full.kind = publisher
        full.year = year
        known[title.slug] = full
        return full
    }

    /// The same name and the same first year. Many titles have started anew under the old name,
    /// and then the year is what tells them apart
    func match(for name: String, year: Int?) async throws -> SiteTitle? {
        guard let year else { return nil }
        var close: [SiteTitle] = []
        for title in try await UniComicsPage.namesakes(of: name, in: titles()) {
            let title = try await details(of: title)
            guard let other = title.year.flatMap({ Int($0) }), abs(other - year) <= 1 else { continue }
            close.append(title)
        }
        // the sources can differ by a year: a cover is dated later than the day of sale
        let exact = close.filter { $0.year == String(year) }
        if exact.count == 1 { return exact[0] }
        return exact.isEmpty && close.count == 1 ? close[0] : nil
    }

    private var known: [String: SiteTitle] = [:]

    /// Everything the site has: 400 KB, so it is taken once a day. The map leaves out most of the
    /// names that begin with a digit, "52" among them. The list of comics to read begins with them
    private func titles() async throws -> [SiteTitle] {
        let file = URL.cachesDirectory.appending(path: "Reading/unicomics.json")
        let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let date, date.distance(to: .now) < 24 * 3600, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([SiteTitle].self, from: data) { return saved }

        let titles = try await UniComicsPage.titles(in: load("map"), and: load("comics/online/page/1"))
        guard !titles.isEmpty else { throw URLError(.cannotParseResponse) }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(titles).write(to: file, options: .atomic)
        return titles
    }

    // MARK: - Issues

    /// A page of a title shows twenty issues, and some of them can't be read. But next to any
    /// issue that can be read stands the list of all the others
    func chapters(of slug: String) async throws -> [Chapter] {
        var page = 1
        while true {
            let html = try await load("comics/series/\(slug)" + (page > 1 ? "/page/\(page)" : ""))
            if let issue = UniComicsPage.firstReadable(in: html) {
                return try await UniComicsPage.issues(in: load("comics/online/\(issue)"))
            }
            page += 1
            guard page <= UniComicsPage.pageCount(in: html) else { return [] }
        }
    }

    func pages(of chapter: Chapter, slug: String) async throws -> [Page] {
        guard let issue = chapter.issue else { throw ReadingError.noPages }
        do {
            let pictures = try await UniComicsPage.pictures(in: load("comics/online/\(issue)"))
            guard !pictures.isEmpty else { throw ReadingError.noPages }
            return pictures.enumerated().map { Page(number: $0 + 1, path: $1, width: 0, height: 0) }
        } catch SourceError.badStatus(404) {
            throw ReadingError.noPages
        }
    }

    func image(of page: Page, isDownload: Bool) async throws -> Data {
        guard let url = URL(string: page.path, relativeTo: Self.site) else { throw URLError(.badURL) }
        if isDownload { try await Task.sleep(until: downloadTurn.take(), clock: .continuous) }
        try await Task.sleep(until: imageTurn.take(), clock: .continuous)
        do {
            let data = try await guest.send(URLRequest(url: url))
            guard !data.isEmpty else { throw URLError(.zeroByteResource) }
            return data
        } catch SourceError.badStatus(404) {
            throw ReadingError.lostPage(page.number)
        }
    }

    private func load(_ path: String) async throws -> String {
        try await Task.sleep(until: turn.take(), clock: .continuous)
        return try await String(decoding: guest.send(URLRequest(url: Self.site.appending(path: path))), as: UTF8.self)
    }
}

// MARK: - Pages of the site

/// Takes what is needed out of the HTML. Knows nothing about the network, so it can be
/// checked on saved pages
nonisolated enum UniComicsPage {

    /// The map goes through the titles twice: by their Russian names and then by the English
    /// ones. Some have only an English name. A card in the list has both, in the same order
    @concurrent
    static func titles(in map: String, and list: String) async -> [SiteTitle] {
        var names: [String: [String]] = [:]
        for link in map.matches(of: /<a href="\/comics\/series\/([a-z0-9-]+)">([^<]+)<\/a>/) {
            names[String(link.1), default: []].append(link.2.trimmingCharacters(in: .whitespaces))
        }
        for card in list.matches(of: /<a href="\/comics\/series\/([a-z0-9-]+)" class="comic-title-link">([\s\S]*?)<\/a>/)
        where names[String(card.1)] == nil {
            let lines = card.2.matches(of: />([^<]+)<\/div>/).map { $0.1.trimmingCharacters(in: .whitespaces) }
            if !lines.isEmpty { names[String(card.1)] = lines }
        }
        return names.map { slug, names in
            // "300" is "300" in both languages
            SiteTitle(slug: slug, name: names.last!, localName: names.first == names.last ? nil : names.first, cover: nil)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func facts(in html: String) -> (publisher: String?, year: String?) {
        func value(of label: String) -> String? {
            html.firstRange(of: "<div class=\"label\">\(label):</div>")
                .flatMap { html[$0.upperBound...].firstMatch(of: /<div class="value">([\s\S]*?)<\/div>/) }?.1
                .replacing(/<[^>]+>/, with: "").trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        }
        return (value(of: "Издательство"), value(of: "Год выпуска"))
    }

    // MARK: Issues

    /// The button in the header leads to the first issue even when that one can't be read,
    /// so only the buttons of the issues themselves count
    static func firstReadable(in html: String) -> String? {
        html.firstMatch(of: /\/comics\/online\/([^"\/]+)" class="btn-common-grid"/).map { String($0.1) }
    }

    static func pageCount(in html: String) -> Int {
        html.matches(of: /<option value="\/comics\/series\/[^"]+\/page\/(\d+)"/).compactMap { Int($0.1) }.max() ?? 1
    }

    @concurrent
    static func issues(in html: String) async -> [Chapter] {
        guard let list = html.firstMatch(of: /<div class="modal-list">([\s\S]*?)<\/div>/)?.1 else { return [] }
        let links = list.matches(of: /<a href="\/?comics\/online\/([^"\/]+)" title="([^"]*)"/)
        return links.map { link in
            // "Batman #23.1"; a story in one book has no number, and it is the first and the last
            let number = link.2.firstMatch(of: /#\s*(\S+)\s*$/).map { String($0.1) } ?? (links.count == 1 ? "1" : "")
            return Chapter(id: self.number(of: String(link.1)), volume: nil, number: number,
                           name: number.isEmpty ? String(link.2) : nil, branch: nil, team: nil, opensAt: nil, issue: String(link.1))
        }
    }

    /// The site has no numbers for its issues, and the library remembers chapters by number.
    /// So it is made out of the name (FNV-1a), always the same for the same issue
    private static func number(of issue: String) -> Int {
        let hash = issue.utf8.reduce(0xcbf29ce484222325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        return Int(hash >> 1)
    }

    /// Only the first address is on the page. The rest differ by the number, and the site
    /// counts them the same way: "01.jpg" or, in a thick book, "001.jpg"
    static func pictures(in html: String) -> [String] {
        guard let first = html.firstMatch(of: /<img[^>]*id="image"[^>]*src="([^"]+)"/)?.1,
              let parts = first.wholeMatch(of: /(.*\/)(\d+)(\.\w+)/) else { return [] }
        let count = html.firstMatch(of: /new Paginator\("paginator1",\s*(\d+)/).flatMap { Int($0.1) } ?? 1
        return (1...max(count, 1)).map { number in
            let zeros = String(repeating: "0", count: max(0, parts.2.count - String(number).count))
            return "\(parts.1)\(zeros)\(number)\(parts.3)"
        }
    }

    // MARK: Search

    /// Titles with all the words of the query, the shortest first. When there are none, those
    /// that have at least half of the words: the sources don't always agree on a name
    @concurrent
    static func rank(_ titles: [SiteTitle], for query: String) async -> [SiteTitle] {
        let asked = words(of: query)
        let telling = asked.filter { !["the", "a", "of", "and"].contains($0) }
        let wanted = telling.isEmpty ? asked : telling
        guard !wanted.isEmpty else { return [] }

        let found = titles.compactMap { title -> (title: SiteTitle, hits: Int, extra: Int)? in
            // a query is written in one of the two languages
            [title.name, title.localName].compactMap(\.self).map { name in
                let own = words(of: name)
                // words are found by their beginning, but the "X" of "X-Men" is a whole word
                let hits = wanted.count { word in own.contains { word.count > 1 ? $0.hasPrefix(word) : $0 == word } }
                return (title, hits, own.count - hits)
            }
            .max { ($0.hits, -$0.extra) < ($1.hits, -$1.extra) }
        }
        let full = found.filter { $0.hits == wanted.count }
        return (full.isEmpty ? found.filter { $0.hits * 2 >= wanted.count } : full)
            .sorted { ($1.hits, $0.extra) < ($0.hits, $1.extra) }
            .prefix(50).map(\.title)
    }

    @concurrent
    static func namesakes(of name: String, in titles: [SiteTitle]) async -> [SiteTitle] {
        let plain = { (name: String) in words(of: name).drop { $0 == "the" } }
        let wanted = plain(name)
        return titles.filter { plain($0.name) == wanted }
    }

    /// The year in "Batman (2011)" is not a part of the name
    private static func words(of name: String) -> [String] {
        name.replacing(/\((19|20)\d\d\)/, with: "").words
    }
}
