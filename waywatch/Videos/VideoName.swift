//
//  VideoName.swift
//  waywatch
//
//  What the name of a file tells: "Dune.Part.Two.2024.1080p.BluRay.mp4" is "Dune Part Two" of 2024.
//  Only a guess to start the search with, the user has the last word
//
import Foundation

nonisolated struct VideoName: Equatable {

    let title: String
    let year: Int?

    init(_ fileName: String) {
        let text = URL(filePath: fileName).deletingPathExtension().lastPathComponent
            // names of teams and sums of the file, never a part of the title
            .replacing(/\[[^\]]*\]/, with: " ")
            .replacing(/[._]+/, with: " ")
        // whatever the first of these finds, the title is over there
        let end = text.firstMatch(of: Self.quality)?.range.lowerBound ?? text.endIndex
        let year = text[..<end].matches(of: /\b(?:19|20)\d\d\b/).last { match in
            // "2012" and "Blade Runner 2049" have a number in the title itself
            match.range.lowerBound > text.startIndex && Int(match.output)! <= Calendar.current.component(.year, from: .now) + 1
        }
        title = Self.trimmed(text[..<(year?.range.lowerBound ?? end)]) ?? Self.trimmed(text[...]) ?? fileName
        self.year = year.flatMap { Int($0.output) }
    }

    /// Where the words about the picture and the sound begin. Words that a title can have as well are left out
    private static let quality = /\b(?:\d{3,4}[pi]|\d{3,4}x\d{3,4}|4k|uhd|blu-?ray|b[dr]-?(?:rip|remux)|remux|web-?dl(?:rip)?|web-?rip|hd-?(?:rip|tv(?:rip)?)|dvd-?(?:rip|scr)|[xh] ?26[45]|hevc|xvid|divx)\b/
        .ignoresCase()

    private static func trimmed(_ text: Substring) -> String? {
        text.replacing(/\s+/, with: " ")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-–—(")))
            .nonEmpty
    }
}
