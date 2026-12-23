//
//  MangaLibClient.swift
//  waywatch
//
//  MangaLib: search, chapters and pages. The API has no documentation, so the fields
//  come from its real answers.
//
//  The app is a guest there: it names itself, asks for one thing a second, and stops
//  for a while as soon as the site says no
//
import Foundation

final class MangaLibClient {

    static let shared = MangaLibClient()

    private static let api = URL(string: "https://api.lib.social/api/")!
    private static let site = "https://mangalib.me/"
    /// MangaLib among the sites that share this API
    private static let siteId = "1"

    private var apiTurn = Turn(every: .seconds(1))
    private var imageTurn = Turn(every: .milliseconds(350))
    private var pausedUntil = Date.distantPast
    private var imageServer: String?

    // MARK: - Titles

    func search(_ query: String) async throws -> [SiteTitle] {
        let titles: [TitleAnswer] = try await load("manga", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "site_id[]", value: Self.siteId),
        ])
        return titles.map { title in
            SiteTitle(
                slug: title.slugUrl,
                name: title.engName?.nonEmpty ?? title.name,
                localName: title.rusName?.nonEmpty,
                kind: title.type?.label,
                year: title.releaseDateString?.nonEmpty,
                cover: title.cover?.thumbnail.flatMap { URL(string: $0) }
            )
        }
    }

    // MARK: - Chapters

    func chapters(of slug: String) async throws -> [Chapter] {
        let chapters: [ChapterAnswer] = try await load("manga/\(slug)/chapters")
        // when a chapter has several translations, stay with the one that has the most chapters
        let counts = chapters.flatMap(\.branches).reduce(into: [Int?: Int]()) { $0[$1.branchId, default: 0] += 1 }
        return chapters.compactMap { chapter in
            guard let branch = chapter.branches.max(by: { counts[$0.branchId, default: 0] < counts[$1.branchId, default: 0] })
            else { return nil }
            return Chapter(
                id: branch.id,
                volume: chapter.volume,
                number: chapter.number,
                name: chapter.name?.nonEmpty,
                branch: branch.branchId,
                team: branch.teams?.first?.name,
                opensAt: branch.restrictedView.flatMap { $0.isOpen == false ? Self.date($0.expiredAt) ?? .distantFuture : nil }
            )
        }
    }

    func pages(of chapter: Chapter, slug: String) async throws -> [Page] {
        var query = [URLQueryItem(name: "number", value: chapter.number), URLQueryItem(name: "volume", value: chapter.volume)]
        if let branch = chapter.branch { query.append(URLQueryItem(name: "branch_id", value: String(branch))) }
        let answer: PagesAnswer = try await load("manga/\(slug)/chapter", query: query)
        let pages = (answer.pages ?? []).map { page in
            Page(number: page.slug, path: page.url, width: page.width ?? 0, height: page.height ?? 0)
        }
        guard !pages.isEmpty else { throw ReadingError.noPages }
        return pages.sorted { $0.number < $1.number }
    }

    func image(of page: Page) async throws -> Data {
        let server = try await currentImageServer()
        // paths come as "//manga/…"; one slash is enough
        let path = "/" + page.path.drop { $0 == "/" }
        guard let url = URL(string: server + path) else { throw URLError(.badURL) }
        try await Task.sleep(until: imageTurn.take(), clock: .continuous)
        return try await picture(at: url)
    }

    func cover(at url: URL) async throws -> Data {
        // covers are small and come from the cache after the first time, so they don't queue
        try await picture(at: url)
    }

    private func picture(at url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        // the site gives its pictures only to its own pages, `AsyncImage` gets a refusal
        request.setValue(Self.site, forHTTPHeaderField: "Referer")
        let data = try await send(request)
        guard !data.isEmpty else { throw URLError(.zeroByteResource) }
        return data
    }

    private func currentImageServer() async throws -> String {
        if let imageServer { return imageServer }
        let constants: ConstantsAnswer = try await load("constants", query: [URLQueryItem(name: "fields[]", value: "imageServers")])
        let server = constants.imageServers.first { $0.id == "main" && $0.siteIds.contains(Int(Self.siteId)!) }
        guard let server else { throw ReadingError.noPages }
        imageServer = server.url
        return server.url
    }

    // MARK: - Requests

    private func load<Answer: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> Answer {
        var url = Self.api.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.siteId, forHTTPHeaderField: "Site-Id")
        try await Task.sleep(until: apiTurn.take(), clock: .continuous)
        let data = try await send(request)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Envelope<Answer>.self, from: data).data
    }

    private func send(_ request: URLRequest) async throws -> Data {
        guard pausedUntil < .now else { throw ReadingError.paused(until: pausedUntil) }
        var request = request
        request.setValue("waywatch/1.0 (personal reader)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200:
            return data
        case 403, 429:
            // asking again right away only makes it worse
            let wait = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 120
            pausedUntil = .now + max(wait, 60)
            throw ReadingError.paused(until: pausedUntil)
        default:
            throw SourceError.badStatus(http.statusCode)
        }
    }

    /// "2027-01-07T17:00:00.000000Z"
    private static func date(_ text: String?) -> Date? {
        text.flatMap { try? Date($0.prefix(19) + "Z", strategy: .iso8601) }
    }
}

enum ReadingError: LocalizedError {
    case noPages
    case paused(until: Date)

    var errorDescription: String? {
        switch self {
        case .noPages: "The site has no pages for this chapter."
        case .paused(let date):
            "The site asked to slow down. Try again after \(date.formatted(.dateTime.hour().minute().locale(.interface)))."
        }
    }
}

/// Spreads requests out, with the same time between them
private struct Turn {
    let every: Duration
    private var next = ContinuousClock.now

    init(every: Duration) { self.every = every }

    /// The moment to wait for. The place in the queue is taken at once, before the waiting starts
    mutating func take() -> ContinuousClock.Instant {
        let turn = max(next, .now)
        next = turn + every
        return turn
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Answers

private extension MangaLibClient {

    /// Every answer is wrapped into "data"
    struct Envelope<Content: Decodable>: Decodable { let data: Content }

    struct TitleAnswer: Decodable {
        let slugUrl: String
        let name: String
        let rusName: String?
        let engName: String?
        let cover: Cover?
        let type: Label?
        let releaseDateString: String?

        struct Cover: Decodable { let thumbnail: String? }
        struct Label: Decodable { let label: String }
    }

    struct ChapterAnswer: Decodable {
        let volume: String
        let number: String
        let name: String?
        let branches: [Branch]

        struct Branch: Decodable {
            let id: Int
            let branchId: Int?
            let teams: [Team]?
            let restrictedView: Restriction?
        }
        struct Team: Decodable { let name: String }
        struct Restriction: Decodable { let isOpen: Bool?; let expiredAt: String? }
    }

    struct PagesAnswer: Decodable {
        /// missing from locked chapters
        let pages: [PageAnswer]?

        struct PageAnswer: Decodable {
            /// number of the page
            let slug: Int
            let url: String
            let width: Int?
            let height: Int?
        }
    }

    struct ConstantsAnswer: Decodable {
        let imageServers: [Server]

        struct Server: Decodable { let id: String; let url: String; let siteIds: [Int] }
    }
}
