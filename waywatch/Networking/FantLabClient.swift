//
//  FantLabClient.swift
//  waywatch
//
//  Books under their Russian titles. The site began with science fiction, but knows the classics and
//  most of today's prose too. It offers its API to other programs, without a key:
//  https://github.com/crealist/FantLab-API
//
import Foundation

struct FantLabClient {

    private static let api = URL(string: "https://api.fantlab.ru/")!
    private static let guest = Guest()
    /// The site names no limit, so it gets the one we keep everywhere
    private static var turn = Turn(every: .seconds(1))

    /// Works opened since the app was started. One answer has both the text and the pages, and they
    /// are asked for one after another
    private static var opened: [Int: Work] = [:]

    func search(_ query: String) async throws -> [Media] {
        let query = ["q": query, "page": "1", "onlymatches": "1"]
        return try await Self.media(from: load("search-works", query: query))
    }

    /// The middle one of all the editions under this very title: the others are collections
    func pages(of id: Int) async throws -> Int? { try await work(id).pages }

    /// With the text about the book. Plays and long novels in several parts have no cover in the
    /// search, and one of the editions lends its own
    func details(of media: Media, id: Int) async throws -> Media {
        let work = try await work(id)
        var media = media
        media.overview = work.overview
        media.poster = media.poster ?? work.cover.map(Self.cover)
        return media
    }

    private func work(_ id: Int) async throws -> Work {
        if let work = Self.opened[id] { return work }
        let work = try await Self.decode(Work.self, from: load("work/\(id)/extended"))
        Self.opened[id] = work
        return work
    }

    private func load(_ path: String, query: [String: String] = [:]) async throws -> Data {
        let url = Self.api.appending(path: path).appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        return try await Self.guest.send(URLRequest(url: url))
    }

    /// A classic has hundreds of editions
    @concurrent
    private static func decode<Answer: Decodable & Sendable>(_ type: Answer.Type, from data: Data) async throws -> Answer {
        try JSONDecoder().decode(type, from: data)
    }

    private static func media(from data: Data) async throws -> [Media] {
        try await decode([Found].self, from: data).filter(\.isBook).map { book in
            Media(
                sourceId: BookOrigin.fantLab(book.work_id).sourceId,
                type: .book,
                name: book.rusname.nonEmpty ?? book.name,
                creator: book.all_autor_rusname.nonEmpty ?? book.all_autor_name.nonEmpty,
                poster: (book.pic_edition_id_auto.nonZero ?? book.pic_edition_id.nonZero).map(cover),
                year: book.year.nonZero,
                rating: book.rating
            )
        }
    }

    private static func cover(of edition: Int) -> URL { URL(string: "https://fantlab.ru/images/editions/big/\(edition)")! }
}

// MARK: - Answers

private extension FantLabClient {

    nonisolated struct Found: Decodable, Sendable {
        let work_id: Int
        /// one of the two can be empty
        let rusname: String
        let name: String
        let all_autor_rusname: String
        let all_autor_name: String
        /// 0 when unknown
        let year: Int
        /// "novel"
        let name_eng: String
        /// "поэма"
        let name_show_im: String
        let markcount: Int
        /// out of 10, in a list of one
        let midmark: [Double]
        let pic_edition_id: Int
        let pic_edition_id_auto: Int

        /// The site keeps every story, article and review as a work of its own. Studies of a novel carry its
        /// name too, and among what has no kind are mostly reviews: there a book is what many have read
        var isBook: Bool {
            switch name_eng {
            case "novel", "epic", "story", "piece", "popular", "documental", "biography", "collection": true
            case "poem": name_show_im == "поэма"
            case "monography", "other": markcount >= 50
            default: false
            }
        }

        var rating: Double? { markcount >= 10 ? midmark.first : nil }
    }

    nonisolated struct Work: Decodable, Sendable {
        let work_name: String?
        let work_description: String?
        let editions_blocks: [String: Block]?

        struct Block: Decodable {
            /// "paper", and also magazines, audio and foreign editions
            let name: String?
            let list: [Edition]?
        }

        struct Edition: Decodable {
            let edition_id: Int
            let name: String?
            let pages: Int?
            /// 0 without a picture
            let pic_num: Int?
        }

        /// In the text there can be tags like [i] and [autor=186]
        var overview: String {
            (work_description ?? "").replacing(/\[\/?\w+(=[^\]]*)?\]/, with: "").replacing("\r\n", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private var own: [Edition] {
            let title = (work_name ?? "").words
            return (editions_blocks ?? [:]).values.first { $0.name == "paper" }?.list?.filter { ($0.name ?? "").words == title } ?? []
        }

        var pages: Int? {
            let pages = own.compactMap { $0.pages?.nonZero }.sorted()
            return pages.isEmpty ? nil : pages[pages.count / 2]
        }

        var cover: Int? { own.last { $0.pic_num ?? 0 > 0 }?.edition_id }
    }
}
