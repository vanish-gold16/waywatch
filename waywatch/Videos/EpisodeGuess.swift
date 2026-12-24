//
//  EpisodeGuess.swift
//  waywatch
//
//  Which episodes the picked files are, as far as their names tell. They are shown to the user before
//  anything is added, so a wrong guess costs a touch
//
import Foundation

struct EpisodeGuess {

    let episodes: [Episode]
    /// The season was only assumed, and there are others
    let isSeasonOpen: Bool

    /// The counts are those of the seasons of a show, or the only one of an anime; empty when nobody knows
    init(names: [String], isAnime: Bool, counts: [Int], season usual: Int) {
        let found = names.map { VideoName($0, isEpisode: true) }
        let numbers = found.filter { isAnime || $0.season == nil }.compactMap(\.episode)
        let first = numbers.min() ?? 1, last = numbers.max() ?? 1

        if isAnime {
            // a second season often goes on with the numbers of the first one: 25, 26 and so on
            let count = counts.first ?? .max
            let behind = last > count && last - first < count ? first - 1 : 0
            var previous = 0
            episodes = found.map { name in
                previous = max(1, name.episode.map { $0 - behind } ?? previous + 1)
                return Episode(season: nil, number: previous)
            }
            isSeasonOpen = false
            return
        }

        // "Fargo 12" is the 12th of the whole show when its season hasn't as many. The last one may not be out yet
        let count = usual < counts.count ? counts[usual - 1] : counts.max() ?? .max
        let isWhole = last > count && last <= counts.reduce(0, +)
        var previous: [Int: Int] = [:]
        episodes = found.map { name in
            var season = name.season ?? usual
            var number = name.episode ?? previous[season, default: 0] + 1
            if isWhole, name.season == nil, name.episode != nil { (season, number) = Self.place(of: number, in: counts) }
            previous[season] = number
            return Episode(season: season, number: number)
        }
        // when none is long enough, another season would change nothing
        let isOneOfThem = !isWhole || counts.contains { $0 >= last }
        isSeasonOpen = isOneOfThem && counts.count > 1 && found.contains { $0.season == nil }
    }

    /// The 12th episode of a show with ten in the first season is the second one of the next
    static func place(of number: Int, in counts: [Int]) -> (season: Int, number: Int) {
        var left = number
        for (index, count) in counts.enumerated() {
            if left <= count { return (index + 1, max(1, left)) }
            left -= count
        }
        return (max(1, counts.count), max(1, left + (counts.last ?? 0)))
    }
}
