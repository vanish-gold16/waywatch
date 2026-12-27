//
//  Ranking.swift
//  waywatch
//
//  Everything the user has rated, best first. Works that show the same number are equal,
//  until the user puts them in an order by hand
//
import Foundation
import SwiftData

struct Ranking {

    struct Entry: Identifiable {
        let place: Int
        let item: LibraryItem
        var id: PersistentIdentifier { item.persistentModelID }
    }

    /// Works that show the same number
    struct Group: Identifiable {
        let score: Int
        /// All of them in order, also what isn't in this list: another type, or a plan
        fileprivate let members: [LibraryItem]
        let entries: [Entry]
        var id: Int { score }
    }

    let groups: [Group]

    var entries: [Entry] { groups.flatMap(\.entries) }

    /// Plans have no place. With a type the places are counted among its works only, but their order is
    /// the same as in the whole list
    init(_ items: [LibraryItem], type: MediaType? = nil) {
        let rated = Dictionary(grouping: items, by: \.shownScore)
        var groups: [Group] = []
        var count = 0
        for score in rated.keys.compactMap(\.self).sorted(by: >) {
            let (byHand, rest) = Self.order(rated[score] ?? [])
            let isListed = { (item: LibraryItem) in item.status != .planned && (type == nil || item.type == type) }
            let first = byHand.filter(isListed), equal = rest.filter(isListed)
            // a place of its own for each one the user has placed, and one for all the others: 1, 2, 3, 3, 5
            let entries = first.enumerated().map { Entry(place: count + $0 + 1, item: $1) }
                + equal.map { Entry(place: count + first.count + 1, item: $0) }
            count += entries.count
            if !entries.isEmpty { groups.append(Group(score: score, members: byHand + rest, entries: entries)) }
        }
        self.groups = groups
    }

    /// Works rated after the user has made the order go below it, by the exact score
    private static func order(_ group: [LibraryItem]) -> (byHand: [LibraryItem], rest: [LibraryItem]) {
        let byHand = group.filter { $0.rankOrder != nil }
        // the last one left of an old order says nothing about the others
        guard byHand.count > 1 else { return ([], group.sorted { $0.score ?? 0 > $1.score ?? 0 }) }
        return (byHand.sorted { $0.rankOrder ?? 0 < $1.rankOrder ?? 0 },
                group.filter { $0.rankOrder == nil }.sorted { $0.score ?? 0 > $1.score ?? 0 })
    }
}

extension ModelContext {

    /// The work takes the place of another one with the same number. Only this one moves: works that the
    /// filter hides stay in the order they had
    func move(_ item: LibraryItem, toPlaceOf other: LibraryItem, in group: Ranking.Group) {
        var order = group.members
        guard let start = order.firstIndex(of: item), let end = order.firstIndex(of: other), start != end else { return }
        order.insert(order.remove(at: start), at: end)
        for (index, item) in order.enumerated() { item.rankOrder = index }
        saveNow()
    }
}
