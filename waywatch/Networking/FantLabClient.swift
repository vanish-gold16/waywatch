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

    /// Works opened since the app was started. One answer has the text, the pages and the authors, and
    /// the screen asks for them at the same time, so here are tasks and not works
    private static var opened: [Int: Task<Work, Error>] = [:]

    /// The site keeps every story, article and series as a work of its own. "Записки охотника" is a cycle
    /// there, "Каштанка" a story, and both are sold as books, unlike "Гарри Поттер", the whole series.
    /// So when the best known work of this very name isn't a book by its kind, the list of editions decides
    func search(_ query: String) async throws -> [Media] {
        let answer = try await load("search-works", query: ["q": query, "page": "1", "onlymatches": "1"])
        let found = try await Self.decode([Found].self, from: answer)
        var books = found.filter(\.isBook).map(Self.media)
        let namesakes = found.filter { $0.title.words == query.words }
        if let known = namesakes.max(by: { $0.markcount < $1.markcount }), !known.isBook, known.markcount >= 10,
           let work = try? await work(known.work_id), work.isPrinted {
            try await books.insert(details(of: Self.media(of: known), id: known.work_id), at: 0)
        }
        return books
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
        let task = Self.opened[id] ?? Task { try await Self.decode(Work.self, from: load("work/\(id)/extended")) }
        Self.opened[id] = task
        do {
            return try await task.value
        } catch {
            // a failure must not stay until the next launch
            Self.opened[id] = nil
            throw error
        }
    }

    // MARK: - Authors

    /// Only those whose page is open: the site hides it until the list of works is complete
    func authors(of id: Int) async throws -> [Person] {
        try await work(id).authors?.filter { $0.type == "autor" && $0.is_opened == 1 }.map {
            Person(sourceId: $0.id, source: .fantLab, name: $0.name, photo: Self.photo(of: $0.id))
        } ?? []
    }

    func profile(of id: Int) async throws -> PersonProfile {
        async let works = load("autor/\(id)/extended")
        async let editions = load("autor/\(id)/alleditions", query: ["editions_blocks": "paper"])
        let author = try await Self.decode(Author.self, from: works)
        return PersonProfile(
            photo: Self.photo(of: id),
            born: author.birthday?.leadingYear?.nonZero,
            died: author.deathday?.leadingYear?.nonZero,
            overview: (author.biography ?? "").withoutSquareTags,
            shelves: .books(try await Self.books(of: author, editions: editions))
        )
    }

    /// The site has everything the author ever wrote, and for the most part it was never a book. A book has an
    /// edition under its own name, and it lends its cover. What isn't a book by its kind needs two of them,
    /// the same as in the search
    @concurrent
    private static func books(of author: Author, editions data: Data) async throws -> [Media] {
        let editions = Dictionary(grouping: try JSONDecoder().decode(Editions.self, from: data).paper) { ($0.name ?? "").words }
        let printed = author.works.filter { editions[$0.title.words]?.count ?? 0 > ($0.isBook ? 0 : 1) }
        // a novel shares its name with a series, a play or an early draft, and the best known one stays
        return printed.sorted { ($0.isBook ? 1 : 0, $0.marks) > ($1.isBook ? 1 : 0, $1.marks) }
            .unique(by: \.title.words)
            .sorted { $0.marks > $1.marks }
            .compactMap { work in
                guard let id = work.work_id else { return nil }
                return Media(
                    sourceId: BookOrigin.fantLab(id).sourceId,
                    type: .book,
                    name: work.title,
                    creator: work.authors?.map(\.name).joined(separator: ", ").nonEmpty,
                    poster: editions[work.title.words]?.last { $0.pic_num ?? 0 > 0 }.map { cover(of: $0.edition_id) },
                    year: work.work_year.flatMap { (1...9999).contains($0) ? $0 : nil },
                    rating: work.marks >= 10 ? work.val_midmark.flatMap(Double.init) : nil
                )
            }
    }

    private nonisolated static func photo(of author: Int) -> URL? { URL(string: "https://fantlab.ru/images/autors/\(author)") }

    // MARK: - Requests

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

    private static func media(of book: Found) -> Media {
        Media(
            sourceId: BookOrigin.fantLab(book.work_id).sourceId,
            type: .book,
            name: book.title,
            creator: book.all_autor_rusname.nonEmpty ?? book.all_autor_name.nonEmpty,
            poster: (book.pic_edition_id_auto.nonZero ?? book.pic_edition_id.nonZero).map(cover),
            // the "Iliad" is from the year 4294966546: that is how the site writes 750 BC
            year: (1...9999).contains(book.year) ? book.year : nil,
            rating: book.rating
        )
    }

    private nonisolated static func cover(of edition: Int) -> URL { URL(string: "https://fantlab.ru/images/editions/big/\(edition)")! }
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

        var title: String { rusname.nonEmpty ?? name }

        var isBook: Bool { FantLabClient.isBook(name_eng, name: name_show_im, marks: markcount) }

        var rating: Double? { markcount >= 10 ? midmark.first : nil }
    }

    nonisolated struct Work: Decodable, Sendable {
        let work_name: String?
        let work_description: String?
        let authors: [Writer]?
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

        var overview: String { (work_description ?? "").withoutSquareTags }

        private var own: [Edition] {
            let title = (work_name ?? "").words
            return (editions_blocks ?? [:]).values.first { $0.name == "paper" }?.list?.filter { ($0.name ?? "").words == title } ?? []
        }

        /// Once isn't enough: that can be a series in one volume
        var isPrinted: Bool { own.count > 1 }

        var pages: Int? {
            let pages = own.compactMap { $0.pages?.nonZero }.sorted()
            return pages.isEmpty ? nil : pages[pages.count / 2]
        }

        var cover: Int? { own.last { $0.pic_num ?? 0 > 0 }?.edition_id }
    }

    nonisolated struct Writer: Decodable, Sendable {
        let id: Int
        let name: String
        /// "autor"
        let type: String?
        /// 1 when there is a page of the author; comes only with a single work
        let is_opened: Int?
    }

    nonisolated struct Author: Decodable, Sendable {
        /// "1962-11-22"
        let birthday: String?
        let deathday: String?
        let biography: String?
        /// Novels, stories, articles, each in a block of its own, and series apart from them
        let works_blocks: Blocks<Shelf>?
        let cycles_blocks: Blocks<Shelf>?

        struct Shelf: Decodable, Sendable { let list: [Entry]? }

        struct Entry: Decodable, Sendable {
            let work_id: Int?
            let work_name: String?
            /// for what has never been translated
            let work_name_orig: String?
            let work_year: Int?
            /// "novel"
            let work_type_name: String?
            /// "поэма"
            let work_type: String?
            /// "7.94"
            let val_midmark: String?
            let val_voters: Int?
            let authors: [Writer]?
            /// Parts of a series
            let children: [Entry]?

            var title: String { work_name?.nonEmpty ?? work_name_orig ?? "" }
            var marks: Int { val_voters ?? 0 }
            var isBook: Bool { FantLabClient.isBook(work_type_name ?? "", name: work_type ?? "", marks: marks) }
            var withParts: [Entry] { [self] + (children ?? []).flatMap(\.withParts) }
        }

        /// One novel can be both among the novels and in its series
        var works: [Entry] {
            let shelves = (works_blocks?.all ?? []) + (cycles_blocks?.all ?? [])
            return shelves.flatMap { $0.list ?? [] }.flatMap(\.withParts).filter { $0.work_id != nil && !$0.title.isEmpty }
        }
    }

    /// Every edition of an author, the latest at the end
    nonisolated struct Editions: Decodable, Sendable {
        let editions_blocks: Blocks<Work.Block>?

        var paper: [Work.Edition] { editions_blocks?.all.first { $0.name == "paper" }?.list ?? [] }
    }

    /// Blocks have numbers for keys, and without a single block the site sends a list instead
    nonisolated struct Blocks<Block: Decodable & Sendable>: Decodable, Sendable {
        let all: [Block]

        init(from decoder: any Decoder) throws {
            all = (try? decoder.singleValueContainer().decode([String: Block].self)).map { Array($0.values) } ?? []
        }
    }

    /// By its kind. Studies of a novel carry its name too, and among what has no kind are mostly
    /// reviews: there a book is what many have read
    nonisolated static func isBook(_ kind: String, name: String, marks: Int) -> Bool {
        switch kind {
        case "novel", "epic", "story", "piece", "popular", "documental", "biography", "collection": true
        case "poem": name == "поэма"
        case "monography", "other": marks >= 50
        default: false
        }
    }
}

private nonisolated extension String {
    /// In the texts of the site there can be tags like [i], [autor=186] and [*]
    var withoutSquareTags: String {
        replacing(/\[(\/?\w+(=[^\]]*)?|\*)\]/, with: "").replacing("\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
