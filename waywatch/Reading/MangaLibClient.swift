//
//  MangaLibClient.swift
//  waywatch
//
//  MangaLib: search, chapters and pages
//
import Foundation

final class MangaLibClient: ChapterSource {

    static let shared = MangaLibClient()

    private static let site = "https://mangalib.me/"

    private let api = LibSocial.mangaLib
    private var imageTurn = Turn(every: .milliseconds(350))
    /// The site names several with the same pictures. The one that has answered goes first
    private var imageServers: [String] = []

    // MARK: - Titles

    func search(_ query: String) async throws -> [SiteTitle] {
        let titles: [TitleAnswer] = try await api.load("manga", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "site_id[]", value: String(api.siteId)),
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
        let chapters: [ChapterAnswer] = try await api.load("manga/\(slug)/chapters")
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
        let answer: PagesAnswer = try await api.load("manga/\(slug)/chapter", query: query)
        let pages = (answer.pages ?? []).map { page in
            Page(number: page.slug, path: page.url, width: page.width ?? 0, height: page.height ?? 0)
        }
        guard !pages.isEmpty else { throw ReadingError.noPages }
        return pages.sorted { $0.number < $1.number }
    }

    /// Downloads keep the same pace as reading
    func image(of page: Page, isDownload: Bool) async throws -> Data {
        // paths come as "//manga/…"; one slash is enough
        let path = "/" + page.path.drop { $0 == "/" }
        for server in try await currentImageServers() {
            guard let url = URL(string: server + path) else { throw URLError(.badURL) }
            try await Task.sleep(until: imageTurn.take(), clock: .continuous)
            do {
                let data = try await picture(at: url)
                imageServers = [server] + imageServers.filter { $0 != server }
                return data
            } catch SourceError.badStatus(404) {
                // on 2026-12-28 the main one had no pages of the titles tried, and the others still had them
            }
        }
        throw ReadingError.lostPage(page.number)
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
        let data = try await LibSocial.guest.send(request)
        guard !data.isEmpty else { throw URLError(.zeroByteResource) }
        return data
    }

    private func currentImageServers() async throws -> [String] {
        guard imageServers.isEmpty else { return imageServers }
        let constants: ConstantsAnswer = try await api.load("constants", query: [URLQueryItem(name: "fields[]", value: "imageServers")])
        let servers = ["main", "secondary", "compress"].compactMap { id in
            constants.imageServers.first { $0.id == id && $0.siteIds.contains(api.siteId) }?.url
        }
        guard !servers.isEmpty else { throw ReadingError.noPages }
        imageServers = servers
        return servers
    }

    /// "2027-01-07T17:00:00.000000Z"
    private static func date(_ text: String?) -> Date? {
        text.flatMap { try? Date($0.prefix(19) + "Z", strategy: .iso8601) }
    }
}

// MARK: - Answers

private extension MangaLibClient {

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
