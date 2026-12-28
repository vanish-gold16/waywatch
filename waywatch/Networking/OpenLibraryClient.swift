//
//  OpenLibraryClient.swift
//  waywatch
//
//  Books under their English titles. Open Library needs no key and allows one request a second
//  to those who don't leave an address
//
import Foundation
import NaturalLanguage

struct OpenLibraryClient {

    private static let site = URL(string: "https://openlibrary.org/")!
    private static let guest = Guest()
    private static var turn = Turn(every: .seconds(1))

    private static let pageSize = 20

    func search(_ query: String) async throws -> [Media] {
        try await books(["q": query, "limit": "30"])
    }

    /// Popular is what most readers have put on their shelves. Only books with enough marks are asked
    /// for: one voter is all it takes to be the best, and without the filter the server gives up
    func list(_ list: CatalogList, page: Int) async throws -> [Media] {
        let (filter, order) = switch list {
        case .popular: ("ratings_count:[100 TO *]", "readinglog")
        case .topRated: ("ratings_count:[150 TO *]", "rating")
        }
        return try await books(["q": filter, "sort": order, "page": String(page), "limit": String(Self.pageSize)])
    }

    /// The middle one of all the editions
    func pages(of id: Int) async throws -> Int? {
        let query = ["q": "key:\"/works/OL\(id)W\"", "fields": "key,number_of_pages_median"]
        let answer = try JSONDecoder().decode(Answer.self, from: await load("search.json", query: query))
        return answer.docs.first?.number_of_pages_median?.nonZero
    }

    /// Readers write it in the language they have read the book in, and only English goes with the rest of the app
    func overview(of id: Int) async throws -> String? {
        let text = try JSONDecoder().decode(Work.self, from: await load("works/OL\(id)W.json")).description?.text ?? ""
        return NLLanguageRecognizer.dominantLanguage(for: text) == .english ? text : nil
    }

    // MARK: - Authors

    /// As many as a book can have. An anthology lists everybody who is in it
    private static let authorLimit = 10

    func authors(of id: Int) async throws -> [Person] {
        let query = ["q": "key:\"/works/OL\(id)W\"", "fields": "key,title,author_name,author_key"]
        let answer = try JSONDecoder().decode(Answer.self, from: await load("search.json", query: query))
        guard let book = answer.docs.first else { return [] }
        var people: [Person] = []
        for (key, name) in zip(book.author_key ?? [], book.author_name ?? []).prefix(Self.authorLimit) {
            guard let id = Int(key.filter(\.isNumber)) else { continue }
            // "村上春樹" is Haruki Murakami, but only his own page says so
            let latin = name.isLatin ? name : try? await author(id).latinName
            // without `default` the site sends an empty picture instead of none
            let photo = URL(string: "https://covers.openlibrary.org/a/olid/\(key)-M.jpg?default=false")
            people.append(Person(sourceId: id, source: .openLibrary, name: latin ?? name, photo: photo))
        }
        return people
    }

    private func author(_ id: Int) async throws -> Author {
        try JSONDecoder().decode(Author.self, from: await load("authors/OL\(id)A.json"))
    }

    func profile(of id: Int) async throws -> PersonProfile {
        let query = [
            "q": "author_key:OL\(id)A", "sort": "readinglog", "limit": "100", "lang": "en",
            "fields": "\(Self.fields),author_key,subject",
        ]
        async let answer = load("search.json", query: query)
        let author = try await author(id)
        let bio = author.bio?.text ?? ""
        let works = try await Self.works(from: answer, of: id, name: author.latinName)
        return PersonProfile(
            photo: author.photos?.first { $0 > 0 }.flatMap { URL(string: "https://covers.openlibrary.org/a/id/\($0)-L.jpg") },
            born: author.birth_date?.year,
            died: author.death_date?.year,
            overview: NLLanguageRecognizer.dominantLanguage(for: bio) == .english ? bio : "",
            shelves: works.isEmpty ? [] : [.init(type: .book, works: works)]
        )
    }

    /// Without what only looks like another book: a translation that nobody has joined with its original,
    /// a set of several, and an adaptation, where the author of the original is one of many
    @concurrent
    private static func works(from data: Data, of author: Int, name: String?) async throws -> [PersonWork] {
        let books = try JSONDecoder().decode(Answer.self, from: data).docs.filter { book in
            !book.isStray && !book.isSet && book.author_name?.count ?? 0 <= 3
                && (book.translation != nil || !book.title.isForeign)
        }
        return books.compactMap { book in
            guard var media = media(of: book) else { return nil }
            if let name, book.author_key?.first == "OL\(author)A" { media.creator = name }
            return PersonWork(media: media, role: nil, isComicBook: book.isComic)
        }.unique(by: \.media.name.words)
    }

    // MARK: - Requests

    private func books(_ query: [String: String]) async throws -> [Media] {
        // with a language the answer names an edition in it next to every work
        let query = query.merging(["fields": Self.fields, "lang": "en"]) { $1 }
        return try await Self.media(from: load("search.json", query: query))
    }

    private static let fields = "key,title,author_name,first_publish_year,publish_year,cover_i,edition_count,ratings_average,ratings_count,"
        + "editions,editions.title,editions.language,editions.cover_i"

    private func load(_ path: String, query: [String: String] = [:]) async throws -> Data {
        let url = Self.site.appending(path: path).appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        return try await Self.guest.send(URLRequest(url: url))
    }

    /// Guessing the language of thirty titles doesn't have to hold up the screen
    @concurrent
    private static func media(from data: Data) async throws -> [Media] {
        try JSONDecoder().decode(Answer.self, from: data).docs.filter { !$0.isStray }.compactMap(media(of:))
    }

    private nonisolated static func media(of book: Book) -> Media? {
        guard let id = book.id else { return nil }
        let translation = book.translation
        return Media(
            sourceId: id,
            type: .book,
            name: translation?.title ?? book.title,
            creator: book.author_name?.first,
            poster: (translation?.cover_i ?? book.cover_i).flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-L.jpg") },
            year: book.year,
            rating: book.rating
        )
    }
}

// MARK: - Answers

private extension OpenLibraryClient {

    nonisolated struct Answer: Decodable {
        let docs: [Book]
    }

    nonisolated struct Book: Decodable {
        /// "/works/OL893414W"
        let key: String
        let title: String
        let author_name: [String]?
        /// "OL26320A", in the same order as the names
        let author_key: [String]?
        let first_publish_year: Int?
        /// of every edition, in any order
        let publish_year: [Int]?
        let cover_i: Int?
        let edition_count: Int?
        let number_of_pages_median: Int?
        /// out of 5
        let ratings_average: Double?
        let ratings_count: Int?
        let editions: Editions?
        /// "Fiction", "Comics & graphic novels, manga"; only for the works of an author
        let subject: [String]?

        struct Editions: Decodable { let docs: [Edition] }

        struct Edition: Decodable {
            let title: String?
            let language: [String]?
            let cover_i: Int?
        }

        var id: Int? { Int(key.filter(\.isNumber)) }

        /// Readers add books themselves, and what one of them has typed in once is rarely a book to look for
        var isStray: Bool { cover_i == nil && edition_count ?? 0 < 2 }

        /// "The Book of Lost Tales [1/2]", "The Hobbit & The Lord of the Rings [collection/set]"
        var isSet: Bool { title.contains(/\[(\d+\/\d+|collection\/set)\]/) }

        /// A novel with a comic made after it has comics among its subjects too, "Coraline" 3 of 29, so a few of
        /// them say nothing. What nobody has given a subject to is mostly one more volume of something
        var isComic: Bool {
            guard let subject, !subject.isEmpty else { return true }
            let comics = subject.count { $0.contains(/comic|graphic novel|manga|bandes? dessin|cartoon/.ignoresCase()) }
            return comics * 8 >= subject.count || (translation?.title ?? title).contains(/\bvol(ume|\.)? ?\d+$/.ignoresCase())
        }

        /// The first year is simply the least of all that readers have typed in, and one slip is enough to
        /// put "The Fall" of 1956 into 1917. A year with nothing after it for so long is taken for a slip:
        /// of 75 books 68 get the right year this way, and 61 without it. Old books do have such gaps
        var year: Int? {
            var years = (publish_year ?? []).sorted()
            while years.count > 2, years[0] >= 1900, years[1] - years[0] > 4 { years.removeFirst() }
            return years.first ?? first_publish_year
        }

        /// A few votes say nothing
        var rating: Double? {
            guard let ratings_average, ratings_count ?? 0 >= 10 else { return nil }
            return ratings_average * 2
        }

        /// A work goes under the title it was written with: "三体", "L'étranger". Everything else in the
        /// app is in English, so such a title gives way to the English edition. An English title stays:
        /// editions carry the name of a series or a subtitle
        var translation: Edition? {
            guard let edition = editions?.docs.first, edition.title != nil, edition.language?.first == "eng" else { return nil }
            return title.isForeign ? edition : nil
        }
    }

    nonisolated struct Author: Decodable {
        let name: String?
        /// "Murakami, Haruki" for 村上春樹, "Homer." for Ὅμηρος
        let personal_name: String?
        let alternate_names: [String]?
        let bio: Work.Article?
        /// As readers have typed it in: "3 January 1892", "1892", "c. 1340"
        let birth_date: String?
        let death_date: String?
        /// -1 for a photo that was taken away
        let photos: [Int]?

        /// The rest of the app is in English, and a name in other letters gives way to one that can be read
        var latinName: String? {
            guard let found = ([name, personal_name].compactMap(\.self) + (alternate_names ?? [])).first(where: \.isLatin)
            else { return nil }
            let parts = found.split(separator: ", ")
            let straight = parts.count == 2 && found != name ? "\(parts[1]) \(parts[0])" : found
            return straight.hasSuffix(".") && found != name ? String(straight.dropLast()) : straight
        }
    }

    nonisolated struct Work: Decodable {
        let description: Article?

        /// A plain text in some works, `{"type": "/type/text", "value": "…"}` in the others
        struct Article: Decodable {
            let text: String

            private enum Key: CodingKey { case value }

            init(from decoder: any Decoder) throws {
                let markdown = try (try? decoder.singleValueContainer().decode(String.self))
                    ?? decoder.container(keyedBy: Key.self).decode(String.self, forKey: .value)
                // under a line go links to other editions
                let own = markdown.split(separator: /\R\s*-{3,}\s*\R/, maxSplits: 1, omittingEmptySubsequences: false)[0]
                    .replacing(/\(\[source\]\[\d+\]\)/.ignoresCase(), with: "")
                    .replacing(/\[([^\]]+)\]\[\d+\]/) { $0.1 }
                    .replacing(/(?m)^\s*\[\d+\]:.*$/, with: "")
                let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                let plain = (try? AttributedString(markdown: String(own), options: options)).map { String($0.characters) }
                text = (plain ?? String(own)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }
}

private nonisolated extension String {
    var isLatin: Bool { contains(where: \.isLetter) && !contains { $0.isLetter && !$0.isLatin } }

    /// Four digits standing alone, so nothing for Homer
    var year: Int? { firstMatch(of: /\b[12]\d{3}\b/).flatMap { Int($0.output) } }

    /// Certainly not in English. A name alone, "Dune" or "Mockingjay", can be from anywhere and is left alone
    var isForeign: Bool {
        if !isLatin, contains(where: \.isLetter) { return true }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(self)
        let guesses = recognizer.languageHypotheses(withMaximum: 3)
        return guesses.contains { $0.key != .english && $0.value >= 0.5 }
    }
}

nonisolated extension Character {
    var isLatin: Bool { unicodeScalars.first.map { $0.value < 0x250 || (0x1E00...0x1EFF).contains($0.value) } ?? false }
    var isCyrillic: Bool { unicodeScalars.first.map { (0x400...0x52F).contains($0.value) } ?? false }
}
