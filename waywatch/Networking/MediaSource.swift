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
    /// For sources that leave the description out of search results
    func overview(of media: Media) async throws -> String
}

extension MediaSource {
    func overview(of media: Media) async throws -> String { media.overview }
}

enum SourceError: LocalizedError {
    case badStatus(Int)
    case missingKey(String)

    var errorDescription: String? {
        switch self {
        case .badStatus(429): "Too many requests. Wait a minute and try again."
        case .badStatus(let code): "The server answered with an error (\(code))."
        case .missingKey(let name): "Add a \(name) key to Secrets.swift."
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

extension String {
    /// "1999-10-15" -> 1999
    var leadingYear: Int? { split(separator: "-").first.flatMap { Int($0) } }

    /// AniList and RAWG send descriptions with HTML tags inside
    var strippingHTML: String {
        let entities = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        var text = replacing(/<br\s*\/?>|<\/p>/.ignoresCase(), with: "\n").replacing(/<[^>]+>/, with: "")
        for (entity, character) in entities { text = text.replacing(entity, with: character) }
        return text.replacing(/\s*\n\s*/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
