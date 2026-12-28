//
//  Guest.swift
//  waywatch
//
//  Good manners on somebody else's site: the app says that it is a program, leaves some time
//  between requests, and stops for a while as soon as the site says no
//
import Foundation

final class Guest {

    /// What the sites hear instead of the name of the app. The system would send that one by itself
    static let usualName = "personal-library/1.0"

    /// The usual session leaves the answers on the disk, this one forgets them together with the app
    private static let forgetful = URLSession(configuration: .ephemeral)

    private let name: String
    private var pausedUntil = Date.distantPast

    init(name: String = usualName) { self.name = name }

    func send(_ request: URLRequest, isKept: Bool = true) async throws -> Data {
        guard pausedUntil < .now else { throw GuestError.paused(until: pausedUntil) }
        var request = request
        request.setValue(name, forHTTPHeaderField: "User-Agent")
        let session = isKept ? URLSession.shared : Self.forgetful
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200:
            return data
        case 403, 420, 429:
            // asking again right away only makes it worse. 420 is how Comic Vine says 429
            let wait = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 120
            pausedUntil = .now + max(wait, 60)
            throw GuestError.paused(until: pausedUntil)
        default:
            throw SourceError.badStatus(http.statusCode)
        }
    }
}

enum GuestError: LocalizedError {
    case paused(until: Date)

    var errorDescription: String? {
        switch self {
        case .paused(let date):
            "The site asked to wait until \(date.formatted(.dateTime.hour().minute().locale(.interface)))."
        }
    }
}

/// Spreads requests out, with the same time between them
struct Turn {
    let every: Duration
    private var next = ContinuousClock.now

    init(every: Duration) { self.every = every }

    /// The moment to wait for. The place in the queue is taken at once, before the waiting starts
    mutating func take() -> ContinuousClock.Instant {
        let turn = max(next, .now)
        next = turn + every
        return turn
    }
}
