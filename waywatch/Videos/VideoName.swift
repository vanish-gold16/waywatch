//
//  VideoName.swift
//  waywatch
//
//  What the name of a file tells: "Dune.Part.Two.2024.1080p.BluRay.mp4" is "Dune Part Two" of 2024, and
//  "Fargo.S02E05.mp4" is an episode of "Fargo". Only a guess to begin with, the user has the last word
//
import Foundation

nonisolated struct VideoName: Equatable {

    let title: String
    let year: Int?
    let season: Int?
    /// nil for a movie
    let episode: Int?

    /// A number that is only a number can belong to a movie as well: "Rocky 4". In a file that is surely
    /// an episode it is the number of the episode
    init(_ fileName: String, isEpisode: Bool = false) {
        let name = URL(filePath: fileName).deletingPathExtension().lastPathComponent
        let text = name
            // names of teams and sums of the file, never a part of the title
            .replacing(/\[[^\]]*\]/, with: " ")
            .replacing(/[._]+/, with: " ")
        // whatever the first of these finds, the title is over there
        let quality = text.firstMatch(of: Self.quality)?.range.lowerBound ?? text.endIndex
        let mark = Self.mark(in: text) ?? (isEpisode ? Self.number(in: text[..<quality]) : nil)
        let end = min(quality, mark?.place.lowerBound ?? quality)
        let year = text[..<end].matches(of: /\b(?:19|20)\d\d\b/).last { match in
            // "2012" and "Blade Runner 2049" have a number in the title itself
            match.range.lowerBound > text.startIndex && Int(match.output)! <= Calendar.current.component(.year, from: .now) + 1
        }
        title = Self.trimmed(text[..<(year?.range.lowerBound ?? end)])
            // "05 Fargo", "S02E05 - Fargo"
            ?? mark.flatMap { $0.place.upperBound < quality ? Self.trimmed(text[$0.place.upperBound..<quality]) : nil }
            ?? Self.trimmed(text[...]) ?? fileName
        self.year = year.flatMap { Int($0.output) }
        season = mark?.season ?? (isEpisode ? Self.season(in: text) : nil)
        // "[Team] Title [05]"
        episode = mark?.number ?? (isEpisode ? name.firstMatch(of: /\[(\d{1,3})(?:v\d)?\]/).flatMap { Int($0.1) } : nil)
    }

    /// Where the words about the picture and the sound begin. Words that a title can have as well are left out
    private static let quality = /\b(?:\d{3,4}[pi]|\d{3,4}x\d{3,4}|4k|uhd|blu-?ray|b[dr]-?(?:rip|remux)|remux|web-?dl(?:rip)?|web-?rip|hd-?(?:rip|tv(?:rip)?)|dvd-?(?:rip|scr)|[xh] ?26[45]|hevc|xvid|divx)\b/
        .ignoresCase()

    private static func trimmed(_ text: Substring) -> String? {
        text.replacing(/\s+/, with: " ")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-–—(,")))
            .nonEmpty
    }

    // MARK: - Episodes

    private typealias Mark = (season: Int?, number: Int, place: Range<String.Index>)

    /// Only what no movie is called like
    private static func mark(in text: String) -> Mark? {
        let whole = [
            /\bs(\d{1,2}) ?[-–]? ?e(?:p|pisode)? ?(\d{1,4})(?!\d)/,
            /\b(\d{1,2})x(\d{2,3})\b/,
            /\bs(\d{1,2}) ?[-–] ?(?!(?:19|20)\d\d)(\d{1,4})\b/,
            /\bseason ?(\d{1,2})\b.*?\bep(?:isode)? ?(\d{1,4})\b/,
            /\b(\d{1,2})(?:-?[йя])? ?сезон\b.*?\b(\d{1,4})(?:-?я)? ?сери[яи]\b/,
            /\bсезон ?(\d{1,2})\b.*?\bсери[яи] ?(\d{1,4})\b/,
        ]
        for pattern in whole {
            guard let match = text.firstMatch(of: pattern.ignoresCase()), let number = Int(match.2) else { continue }
            return (Int(match.1), number, match.range)
        }
        for pattern in [/\b(\d{1,4})(?:-?я)? ?серия\b/, /\bсерия ?(\d{1,4})\b/] {
            guard let match = text.firstMatch(of: pattern.ignoresCase()), let number = Int(match.1) else { continue }
            return (nil, number, match.range)
        }
        return nil
    }

    /// "Episode 5", "E05", "One Piece - 1122", "05 The Phoenix", and after them any number at all that isn't a year
    private static func number(in text: Substring) -> Mark? {
        let patterns = [
            /\bep(?:isode)? ?(\d{1,4})\b/,
            /\be(\d{1,4})\b/,
            /[-–] ?(?!(?:19|20)\d\d)(\d{1,4})(?:v\d)?(?= *$| *[-–(])/,
            /^ *(?!(?:19|20)\d\d)(\d{1,4})\b/,
        ]
        for pattern in patterns {
            guard let match = text.firstMatch(of: pattern.ignoresCase()), let number = Int(match.1) else { continue }
            return (nil, number, match.range)
        }
        guard let match = text.matches(of: /\b(?!(?:19|20)\d\d)(\d{1,4})(?:v\d)?\b/).last, let number = Int(match.1) else { return nil }
        return (nil, number, match.range)
    }

    private static func season(in text: String) -> Int? {
        for pattern in [/\bs(\d{1,2})\b/, /\bseason ?(\d{1,2})\b/, /\b(\d{1,2})(?:-?й)? ?сезон\b/, /\bсезон ?(\d{1,2})\b/] {
            if let match = text.firstMatch(of: pattern.ignoresCase()) { return Int(match.1) }
        }
        return nil
    }
}
