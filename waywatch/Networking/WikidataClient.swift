//
//  WikidataClient.swift
//  waywatch
//
//  Who is who. Every database counts people in its own way, and Wikidata keeps the numbers of a person
//  in all of them side by side. Works without a key: https://query.wikidata.org
//
import Foundation

struct WikidataClient {

    private static let api = URL(string: "https://query.wikidata.org/sparql")!
    private static let guest = Guest()
    private static var turn = Turn(every: .seconds(1))

    /// The numbers of a person in all the databases, their own one too. Empty for those Wikidata doesn't know
    func numbers(of person: Person) async throws -> [PeopleDatabase: Int] {
        guard let own = person.source.property else { return [:] }
        let properties = Self.databases.compactMap(\.property).map { "wdt:\($0)" }.joined(separator: " ")
        let query = """
            SELECT ?person ?property ?id WHERE {
              ?person wdt:\(own) "\(person.source.spelling(of: person.sourceId))" .
              VALUES ?property { \(properties) }
              ?person ?property ?id .
            }
            """
        let url = Self.api.appending(queryItems: [URLQueryItem(name: "query", value: query), URLQueryItem(name: "format", value: "json")])
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        let found = try await JSONDecoder().decode(Answer.self, from: Self.guest.send(URLRequest(url: url))).results.bindings
        // one number under two people is somebody's mistake, and the works of a stranger are worse than none
        guard Set(found.map(\.person.value)).count == 1 else { return [:] }
        return Self.databases.reduce(into: [:]) { numbers, database in
            // of two pages about one person the older one is usually the fuller
            numbers[database] = found.filter { $0.property.value.split(separator: "/").last.map(String.init) == database.property }
                .compactMap { database.number(in: $0.id.value) }.min()
        }
    }

    /// Apple has one number for the books and for the music, so it is here once
    private static let databases: [PeopleDatabase] = [.tmdb, .aniList, .comicVine, .openLibrary, .fantLab, .appleMusic]
}

private nonisolated extension PeopleDatabase {

    /// Where Wikidata keeps the numbers of this database. It has none for studios of IGDB
    var property: String? {
        switch self {
        case .tmdb: "P4985"
        case .aniList: "P11227"
        case .comicVine: "P5905"
        case .openLibrary: "P648"
        case .fantLab: "P7433"
        case .appleMusic, .appleBooks: "P2850"
        case .igdb: nil
        }
    }

    func spelling(of number: Int) -> String {
        switch self {
        case .comicVine: "4040-\(number)"
        case .openLibrary: "OL\(number)A"
        default: String(number)
        }
    }

    /// Camus has two numbers in Comic Vine: as an author, and as a character, which begins with 4005
    func number(in text: String) -> Int? {
        Int(text.filter(\.isWholeNumber).trimmingPrefix(self == .comicVine ? "4040" : ""))
            .flatMap { spelling(of: $0) == text ? $0 : nil }
    }
}

// MARK: - Answer

private extension WikidataClient {

    struct Answer: Decodable {
        let results: Results

        struct Results: Decodable { let bindings: [Row] }

        struct Row: Decodable {
            let person: Value
            /// "http://www.wikidata.org/prop/direct/P4985"
            let property: Value
            let id: Value
        }

        struct Value: Decodable { let value: String }
    }
}
