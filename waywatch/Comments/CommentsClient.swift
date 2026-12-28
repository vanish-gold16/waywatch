//
//  CommentsClient.swift
//  waywatch
//
//  Comments of MangaLib and AnimeLib, in parts of 25 threads like on the site
//
import Foundation

enum CommentsClient {

    struct Part: Sendable {
        let threads: [CommentThread]
        let hasMore: Bool
    }

    private struct Key: Hashable {
        let question: CommentQuestion
        let number: Int
    }

    /// Opened twice in a row, the same comments don't have to come from the site again
    private static var recent: [Key: (part: Part, date: Date)] = [:]
    private static let freshness: TimeInterval = 600

    /// Parts count from one
    static func part(_ number: Int, of question: CommentQuestion) async throws -> Part {
        recent = recent.filter { $0.value.date.distance(to: .now) < freshness }
        let key = Key(question: question, number: number)
        if let known = recent[key] { return known.part }

        let topic = question.topic
        var query = [
            URLQueryItem(name: "page", value: String(number)),
            URLQueryItem(name: "post_id", value: topic.id),
            URLQueryItem(name: "post_type", value: topic.kind.rawValue),
        ]
        if let page = question.page { query.append(URLQueryItem(name: "post_page", value: String(page))) }
        query += question.order.query
        let (answer, hasMore): (Answer, Bool) = try await topic.site.loadPart("comments", query: query)
        let part = Part(threads: await threads(of: answer), hasMore: hasMore)
        recent[key] = (part, .now)
        return part
    }

    /// The user has asked for fresh ones
    static func forget(_ question: CommentQuestion) { recent = recent.filter { $0.key.question != question } }

    /// A popular chapter has hundreds of answers in one part
    @concurrent
    private nonisolated static func threads(of answer: Answer) async -> [CommentThread] {
        let replies = Dictionary(grouping: answer.replies) { $0.rootId ?? 0 }
        return answer.root.map { root in
            CommentThread(first: Comment(root), replies: talk(under: root, of: replies[root.id] ?? []))
        }
    }

    private nonisolated static func talk(under root: Answer.Item, of replies: [Answer.Item]) -> [Comment] {
        let known = Dictionary(replies.map { ($0.id, $0) }) { first, _ in first }
        // an answer to a deleted comment goes to the first one
        let answers = Dictionary(grouping: known.values) { reply in
            reply.parentComment.flatMap { known[$0]?.id } ?? root.id
        }
        var talk: [Comment] = []
        // the next one to write down is at the end
        var waiting = (answers[root.id] ?? []).sorted { $0.id > $1.id }.map { ($0, 1) }
        while let (reply, depth) = waiting.popLast() {
            var comment = Comment(reply)
            comment.depth = depth
            if depth > 1 { comment.addressee = reply.parentComment.flatMap { known[$0]?.user?.username } }
            talk.append(comment)
            waiting += (answers[reply.id] ?? []).sorted { $0.id > $1.id }.map { ($0, depth + 1) }
        }
        return talk
    }
}

private extension CommentOrder {
    var query: [URLQueryItem] {
        let (field, direction) = switch self {
        case .popular: ("votes_up", "desc")
        case .newest: ("id", "desc")
        case .oldest: ("id", "asc")
        }
        return [URLQueryItem(name: "sort_by", value: field), URLQueryItem(name: "sort_type", value: direction)]
    }
}

// MARK: - Answers

private nonisolated extension CommentsClient {

    struct Answer: Decodable, Sendable {
        let root: [Item]
        /// Of all the threads in this part, and all of them at once
        let replies: [Item]

        struct Item: Decodable, Sendable {
            let id: Int
            let rootId: Int?
            let parentComment: Int?
            let postPage: Int?
            /// HTML
            let comment: String
            let createdAt: String
            let user: User?
            let votes: Votes?
        }
        struct User: Decodable, Sendable { let username: String }
        struct Votes: Decodable, Sendable { let up: Int; let down: Int }
    }
}

private nonisolated extension Comment {
    init(_ answer: CommentsClient.Answer.Item) {
        self.init(
            id: answer.id,
            author: answer.user?.username ?? "Deleted user",
            // "2020-05-27T12:03:17.000000Z"
            date: (try? Date(answer.createdAt.prefix(19) + "Z", strategy: .iso8601)) ?? .distantPast,
            page: answer.postPage,
            likes: answer.votes?.up ?? 0,
            dislikes: answer.votes?.down ?? 0,
            text: CommentText(html: answer.comment)
        )
    }
}

// MARK: - Pictures

/// Stickers, and what people attach
enum CommentPictures {

    /// Its own one: a refusal about somebody's picture must not stop the reading
    private static let guest = Guest()
    private static var turn = Turn(every: .milliseconds(350))
    private static let cache = NSCache<NSURL, NSData>()

    static func load(_ url: URL) async throws -> Data {
        if let known = cache.object(forKey: url as NSURL) { return known as Data }
        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        // given only to the site's own pages, like the pages of manga
        request.setValue("https://mangalib.me/", forHTTPHeaderField: "Referer")
        try await Task.sleep(until: turn.take(), clock: .continuous)
        let data = try await guest.send(request, isKept: false)
        cache.setObject(data as NSData, forKey: url as NSURL)
        return data
    }
}
