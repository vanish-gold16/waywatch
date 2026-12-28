//
//  MediaSource.swift
//  waywatch
//
//  What every database of works can do, and the helpers they share
//
import Foundation

/// Ready-made lists shown on the home screen
enum CatalogList: String, Hashable {
    case popular
    case topRated
}

protocol MediaSource {
    func search(_ query: String, type: MediaType) async throws -> [Media]
    /// Pages start at 1; an empty array means there is nothing further
    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media]
    func length(of media: Media) async throws -> MediaLength
    /// The same work with what the search has left out
    func details(of media: Media) async throws -> Media
}

/// A source that also knows who made a work
protocol PeopleSource {
    /// Those who made it go first, and those who play in it after them
    func credits(of media: Media) async throws -> [Credit]
    func profile(of person: Person) async throws -> PersonProfile
}

/// How long a work is, as far as its source knows
struct MediaLength {
    /// Episodes, chapters, issues or pages in the finished work
    var units: Int? = nil
    /// The same while it is still coming out: how many there are so far
    var released: Int? = nil
    /// Length of one episode, or of the whole movie or album
    var minutes: Int? = nil
    /// Episodes in every season of a show, from the first one
    var seasons: [Int] = []
}

extension MediaSource {
    /// IGDB has no single length for a game
    func length(of media: Media) async throws -> MediaLength { MediaLength() }
    /// Only the search for books comes without the text about them
    func details(of media: Media) async throws -> Media { media }
}

enum SourceError: LocalizedError {
    case badStatus(Int)
    case missingKey(String)
    case wrongKey(String)

    var errorDescription: String? {
        switch self {
        case .badStatus(429): "Too many requests. Wait a minute and try again."
        case .badStatus(let code): "The server answered with an error (\(code))."
        case .missingKey(let name): "Add a \(name) key to Secrets.swift."
        case .wrongKey(let name): "\(name) didn't accept the key from Secrets.swift."
        }
    }
}

enum HTTP {
    /// Sends the request and decodes the answer; "the_word" in JSON becomes `theWord`
    static func load<Answer: Decodable>(_ request: URLRequest, as type: Answer.Type = Answer.self) async throws -> Answer {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200 else { throw SourceError.badStatus(http.statusCode) }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Answer.self, from: data)
    }
}

nonisolated extension Sequence {
    /// The first one of every kind, in the same order
    func unique<ID: Hashable>(by id: (Element) -> ID) -> [Element] {
        var seen: Set<ID> = []
        return filter { seen.insert(id($0)).inserted }
    }
}

nonisolated extension Int {
    /// Sources write 0 when they don't know
    var nonZero: Int? { self == 0 ? nil : self }
}

nonisolated extension String {
    /// Sites write an empty line when there is nothing to say
    var nonEmpty: String? { isEmpty ? nil : self }

    /// Shops and books describe themselves in HTML
    var withoutTags: String {
        replacing(/<br\s*\/?>/, with: "\n")
            .replacing(/<[^>]+>/, with: "")
            .replacing("&#xa0;", with: " ")
            .replacing("&quot;", with: "\"")
            .replacing("&lt;", with: "<")
            .replacing("&gt;", with: ">")
            .replacing("&amp;", with: "&")
            .replacing(/\n\s*\n\s*/, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "1999-10-15" -> 1999
    var leadingYear: Int? { split(separator: "-").first.flatMap { Int($0) } }

    /// Names are compared by words: "Spider-Man & Silk" -> ["spider", "man", "and", "silk"],
    /// "B.P.R.D." -> ["bprd"]
    var words: [String] {
        replacing(/['’.]/, with: "")
            .replacing("&", with: " and ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// AniList sends descriptions with HTML tags inside
    var strippingHTML: String {
        let entities = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        var text = replacing(/<br\s*\/?>|<\/p>/.ignoresCase(), with: "\n").replacing(/<[^>]+>/, with: "")
        for (entity, character) in entities { text = text.replacing(entity, with: character) }
        return text.replacing(/\s*\n\s*/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
