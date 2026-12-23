//
//  Reading.swift
//  waywatch
//
//  Reading manga inside the app. Everything that depends on a site lives in this folder,
//  and the switch below turns all of it off: with it on, the app is for personal use only
//
import Foundation

enum Reading {
    static let isEnabled = true

    static func isAvailable(for type: MediaType) -> Bool { isEnabled && type == .manga }
}

/// A title on the site, before it is linked to a work from the library
struct SiteTitle: Identifiable, Hashable {
    /// "34466--jeonjijeog-dogja-sijeom_", the site's own name for the title
    let slug: String
    let name: String
    /// in the language of the site
    let localName: String?
    /// "Манга", "Манхва"
    let kind: String?
    let year: String?
    let cover: URL?

    var id: String { slug }
}

struct Chapter: Codable, Identifiable, Hashable {
    let id: Int
    let volume: String
    /// can be "10.5"
    let number: String
    let name: String?
    /// one of several translations of the same chapter
    let branch: Int?
    let team: String?
    /// early access is paid; the chapter opens for everybody on this day
    let opensAt: Date?

    var isLocked: Bool { opensAt.map { $0 > .now } ?? false }
    var title: String { "Chapter \(number)" }
}

struct Page: Codable, Hashable, Identifiable {
    let number: Int
    /// without the server
    let path: String
    let width: Int
    let height: Int

    var id: Int { number }
}
