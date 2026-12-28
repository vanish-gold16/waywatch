//
//  CommentText.swift
//  waywatch
//
//  The sites send comments in HTML: paragraphs, quotes, stickers and spoilers. A spoiler has to stay closed until
//  it is touched, so the text is taken apart into runs, and every run knows which spoiler it is in
//
import SwiftUI

nonisolated struct CommentText: Sendable {

    enum Block: Sendable {
        case words([Run], isQuote: Bool)
        case picture(Picture)
    }

    struct Run: Sendable {
        var text: String
        var style: InlinePresentationIntent = []
        var isUnderlined = false
        var link: URL?
        /// Its place in `spoilers`
        var spoiler: Int?

        func looksLike(_ other: Run) -> Bool {
            style == other.style && isUnderlined == other.isUnderlined && link == other.link && spoiler == other.spoiler
        }
    }

    struct Picture: Sendable {
        let url: URL
        let isSticker: Bool
        let spoiler: Int?
    }

    let blocks: [Block]
    /// What stands on every one while it is closed, nil when the author hasn't named it
    let spoilers: [String?]

    init(html: String) {
        var parser = CommentParser()
        parser.read(html)
        blocks = parser.blocks
        spoilers = parser.spoilers
    }

    /// With the spoilers closed
    var plain: String {
        blocks.compactMap { block in
            guard case .words(let runs, _) = block else { return nil }
            return String(attributed(runs, open: []).characters)
        }
        .joined(separator: "\n")
    }

    // MARK: - Spoilers

    private static let scheme = "spoiler"

    /// A closed spoiler is a link, so it can stand in the middle of a line
    func attributed(_ runs: [Run], open: Set<Int>) -> AttributedString {
        var text = AttributedString()
        var closed: Int?
        for run in runs {
            if let spoiler = run.spoiler, !open.contains(spoiler) {
                // it can be of several runs, but the label is one
                if closed != spoiler {
                    // people don't always leave a space around it
                    var label = AttributedString("\u{A0}\(label(of: spoiler))\u{A0}")
                    label.link = URL(string: "\(Self.scheme):\(spoiler)")
                    label.backgroundColor = Color(.secondarySystemFill)
                    text += label
                }
                closed = spoiler
                continue
            }
            closed = nil
            var piece = AttributedString(run.text)
            piece.inlinePresentationIntent = run.style
            if run.isUnderlined { piece.underlineStyle = .single }
            piece.link = run.link
            text += piece
        }
        return text
    }

    func label(of spoiler: Int) -> String { spoilers[spoiler].map { "Spoiler: \($0)" } ?? "Spoiler" }

    /// nil when the link goes somewhere for real
    static func spoiler(behind link: URL) -> Int? {
        link.scheme == scheme ? Int(link.absoluteString.dropFirst(scheme.count + 1)) : nil
    }
}

/// The site cleans the HTML before it gives it away, so there is little to be afraid of: an unknown tag is
/// skipped, and one that isn't closed ends with the comment
private nonisolated struct CommentParser {

    private(set) var blocks: [CommentText.Block] = []
    private(set) var spoilers: [String?] = []

    private var runs: [CommentText.Run] = []
    /// Line ends one after another; two make an empty line, and more are never needed
    private var lineEnds = 0
    private var open: [(tag: String, role: Role)] = []

    private enum Role: Equatable {
        case none, quote, underlined
        case style(InlinePresentationIntent)
        case link(URL?)
        case spoiler(Int)
        /// The words inside are the name of the last spoiler
        case spoilerName
        /// A card of another title. Its name is already written down as a link
        case card
    }

    /// The server that keeps the stickers; they come without one
    private static let pictures = URL(string: "https://cover.imglib.info")
    /// What the site writes on a spoiler without a name
    private static let usualName = "спойлер"

    mutating func read(_ html: String) {
        var rest = html[...]
        while let start = rest.firstIndex(of: "<") {
            write(rest[..<start])
            rest = rest[start...]
            guard let tag = Tag(at: &rest) else {
                // just a sign
                write("<")
                rest = rest.dropFirst()
                continue
            }
            if tag.isClosing { close(tag.name) } else { begin(tag) }
        }
        write(rest)
        finishBlock()
    }

    // MARK: - Tags

    private mutating func begin(_ tag: Tag) {
        let classes = Set((tag["class"] ?? "").split(separator: " "))
        var role = Role.none
        switch tag.name {
        case "br":
            return endLine()
        case "img":
            return add(tag, isSticker: classes.contains("sticker-img-node"))
        case "hr", "wbr", "input":
            return
        case "blockquote":
            finishBlock()
            role = .quote
        case "p", "div", "li":
            startLine()
        case "b", "strong": role = .style(.stronglyEmphasized)
        case "i", "em": role = .style(.emphasized)
        case "s", "del", "strike": role = .style(.strikethrough)
        case "u": role = .underlined
        case "a": role = .link(tag["href"].flatMap { Self.address($0) })
        default: break
        }
        if classes.contains("comment-title-attachment") {
            // the address is on a tag inside of it, but the name is enough to know what it is about
            if let name = tag["data-title"]?.nonEmpty { write(name[...]) }
            role = .card
        } else if !classes.isDisjoint(with: ["spoiler-node", "comment__spoiler", "mark-spoiler"]) {
            role = .spoiler(spoilers.count)
            spoilers.append(tag["data-spoiler-text"].flatMap(Self.name))
        } else if classes.contains("spoiler-title") {
            role = .spoilerName
        }
        open.append((tag.name, role))
    }

    private mutating func close(_ name: String) {
        guard let place = open.lastIndex(where: { $0.tag == name }) else { return }
        // the quote has to be still open for its last words
        if open[place...].contains(where: { $0.role == .quote }) { finishBlock() }
        open.removeSubrange(place...)
        switch name {
        // an empty paragraph is an empty line
        case "p": endLine()
        case "div", "li": startLine()
        default: break
        }
    }

    private mutating func add(_ tag: Tag, isSticker: Bool) {
        guard !open.contains(where: { $0.role == .card }), let url = tag["src"].flatMap({ Self.address($0) }) else { return }
        finishBlock()
        blocks.append(.picture(CommentText.Picture(url: url, isSticker: isSticker, spoiler: look.spoiler)))
    }

    private static func address(_ text: String) -> URL? {
        guard let url = URL(string: text, relativeTo: pictures)?.absoluteURL, url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }

    private static func name(of spoiler: String) -> String? {
        let name = spoiler.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.lowercased() == usualName ? nil : name.nonEmpty
    }

    // MARK: - Words

    /// An empty run with everything that the open tags say
    private var look: CommentText.Run {
        open.reduce(into: CommentText.Run(text: "")) { run, element in
            switch element.role {
            case .style(let style): run.style.insert(style)
            case .underlined: run.isUnderlined = true
            case .link(let url): run.link = url ?? run.link
            // the outer one goes first: what is inside opens together with it
            case .spoiler(let index): run.spoiler = run.spoiler ?? index
            case .none, .quote, .spoilerName, .card: break
            }
        }
    }

    private mutating func write(_ html: Substring) {
        guard !html.isEmpty, !open.contains(where: { $0.role == .card }) else { return }
        let text = html.withoutEntities
        if open.contains(where: { $0.role == .spoilerName }) {
            if let last = spoilers.indices.last { spoilers[last] = Self.name(of: text) }
            return
        }
        // in HTML a line end is a space, and many spaces are one
        var words = ""
        for character in text {
            if character.isSpace {
                let isAtStart = words.isEmpty && (runs.isEmpty || lineEnds > 0 || runs.last?.text.last == " ")
                if !isAtStart, words.last != " " { words.append(" ") }
            } else {
                words.append(character)
            }
        }
        guard !words.isEmpty else { return }
        add(words)
        lineEnds = 0
    }

    private mutating func add(_ words: String) {
        var run = look
        run.text = words
        if let last = runs.last, last.looksLike(run) {
            runs[runs.count - 1].text += words
        } else {
            runs.append(run)
        }
    }

    private mutating func endLine() {
        guard !runs.isEmpty, lineEnds < 2 else { return }
        lineEnds += 1
        // the line end after a spoiler is outside of it, or it would be hidden too
        add("\n")
    }

    private mutating func startLine() { if lineEnds == 0 { endLine() } }

    private mutating func finishBlock() {
        // there is always something after the last word: a line end, a space
        while let last = runs.last {
            let text = String(last.text.reversed().drop(while: \.isSpace).reversed())
            if text.isEmpty {
                runs.removeLast()
            } else {
                runs[runs.count - 1].text = text
                break
            }
        }
        if !runs.isEmpty { blocks.append(.words(runs, isQuote: open.contains { $0.role == .quote })) }
        runs = []
        lineEnds = 0
    }
}

private nonisolated struct Tag {

    let name: String
    let isClosing: Bool
    private let attributes: Substring

    /// Takes the tag away from the text. nil when it isn't one: "<3"
    init?(at text: inout Substring) {
        var rest = text.dropFirst()
        isClosing = rest.first == "/"
        if isClosing { rest = rest.dropFirst() }
        name = rest.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }.lowercased()
        guard name.first?.isLetter == true else { return nil }
        rest = rest.dropFirst(name.count)
        // inside of the quotes ">" is a sign like any other
        var quote: Character?
        let end = rest.firstIndex { character in
            if let current = quote {
                if character == current { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else {
                return character == ">"
            }
            return false
        }
        guard let end else { return nil }
        attributes = rest[..<end]
        text = rest[rest.index(after: end)...]
    }

    subscript(attribute: String) -> String? {
        for quote in ["\"", "'"] {
            guard let start = attributes.firstRange(of: " \(attribute)=\(quote)")?.upperBound else { continue }
            return attributes[start...].prefix { String($0) != quote }.withoutEntities
        }
        return nil
    }
}

private nonisolated extension Character {
    /// The face ( ͡° ͜ʖ ͡°) has signs that sit on a space, and the space alone would take them away
    var isSpace: Bool { unicodeScalars.allSatisfy(\.properties.isWhitespace) }
}

private nonisolated extension Substring {
    /// "&quot;", "&#039;", "&#x27;"
    var withoutEntities: String {
        guard contains("&") else { return String(self) }
        var text = "", rest = self
        while let start = rest.firstIndex(of: "&") {
            text += rest[..<start]
            rest = rest[start...].dropFirst()
            guard let end = rest.prefix(10).firstIndex(of: ";"), let character = Self.character(rest[..<end]) else {
                text += "&"
                continue
            }
            text.append(character)
            rest = rest[rest.index(after: end)...]
        }
        return text + rest
    }

    private static func character(_ entity: Substring) -> Character? {
        switch entity {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        case "mdash": return "—"
        case "ndash": return "–"
        case "laquo": return "«"
        case "raquo": return "»"
        case "hellip": return "…"
        default:
            guard entity.first == "#" else { return nil }
            let digits = entity.dropFirst()
            let code = digits.first?.lowercased() == "x" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return code.flatMap(Unicode.Scalar.init).map(Character.init)
        }
    }
}
