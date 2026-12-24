//
//  ScoreCard.swift
//  waywatch
//
//  How the user's score out of 100 is made.
//
//  The idea comes from «Риса за творчество»: four marks for the craft are added up,
//  and one mark for the impression multiplies the sum. The scale here is 100 instead
//  of 90, and every type of media has criteria of its own.
//
//      score = (sum of 4 craft marks) × 1.5 × multiplier
//
//  Marks go from 1 to 10. The craft alone gives 60 at most; the multiplier goes from
//  ×1.00 to ×1.67 and brings a perfect work to 100. The formula is the same for all
//  types, so that a game and an album can stand in one ranking.
//
import Foundation

struct ScoreCard {

    struct Criterion: Identifiable, Hashable {
        let title: String
        let hint: String
        var id: String { title }
    }

    let craft: [Criterion]
    let impression: Criterion

    /// Marks are stored in this order: the craft first, the impression last
    var criteria: [Criterion] { craft + [impression] }

    static let markRange = 1...10
    static let craftCount = 4

    /// ×1.00 for 1, ×1.67 for 10
    static func multiplier(for mark: Int) -> Double {
        1 + Double(mark - 1) / 9 * (2.0 / 3.0)
    }

    static func total(of marks: [Int]) -> Double? {
        guard marks.count == craftCount + 1, let impression = marks.last else { return nil }
        let craft = marks.dropLast().reduce(0, +)
        return Double(craft) * 1.5 * multiplier(for: impression)
    }

    /// The score in a word. The bounds sit just under "all marks are 9", "all are 8" and so on.
    /// Rounded first, so that the word always matches the number on screen
    static func verdict(for score: Double) -> String {
        switch score.rounded() {
        case 86...: "Masterpiece"
        case 72..<86: "Excellent"
        case 60..<72: "Great"
        case 49..<60: "Good"
        case 38..<49: "Mixed"
        case 20..<38: "Weak"
        default: "Awful"
        }
    }
}

extension MediaType {
    var scoreCard: ScoreCard {
        switch self {
        case .movie:
            ScoreCard(
                craft: [
                    .init(title: "Story", hint: "Plot, ideas and dialogue"),
                    .init(title: "Directing", hint: "Pacing, tension, control of the scene"),
                    .init(title: "Acting", hint: "Do you believe these people"),
                    .init(title: "Picture & Sound", hint: "Camera, editing, music"),
                ],
                impression: .init(title: "Aftertaste", hint: "Does it stay with you after the credits")
            )
        case .show:
            ScoreCard(
                craft: [
                    .init(title: "Story", hint: "Plot, ideas and dialogue"),
                    .init(title: "Characters", hint: "Writing, acting, how they change"),
                    .init(title: "Consistency", hint: "Does it hold up season after season"),
                    .init(title: "Picture & Sound", hint: "Camera, editing, music"),
                ],
                impression: .init(title: "Pull", hint: "How hard it is not to start the next episode")
            )
        case .anime:
            ScoreCard(
                craft: [
                    .init(title: "Story", hint: "Plot, ideas, pacing"),
                    .init(title: "Characters", hint: "Writing and how they change"),
                    .init(title: "Animation", hint: "Movement, style, direction"),
                    .init(title: "Sound", hint: "Voices, soundtrack, openings"),
                ],
                impression: .init(title: "Feels", hint: "Goosebumps, tears, hype")
            )
        case .manga:
            ScoreCard(
                craft: [
                    .init(title: "Story", hint: "Plot, ideas, dialogue"),
                    .init(title: "Characters", hint: "Writing and how they change"),
                    .init(title: "Art", hint: "Drawing, detail, own style"),
                    .init(title: "Paneling", hint: "How the page leads the eye, pacing"),
                ],
                impression: .init(title: "Grip", hint: "One more chapter and then sleep")
            )
        case .game:
            ScoreCard(
                craft: [
                    .init(title: "Gameplay", hint: "Mechanics, controls, challenge"),
                    .init(title: "World & Story", hint: "Setting, plot, characters"),
                    .init(title: "Look & Sound", hint: "Art direction, music, audio"),
                    .init(title: "Depth", hint: "Content, variety, polish"),
                ],
                impression: .init(title: "Flow", hint: "How completely you lose track of time")
            )
        case .album:
            ScoreCard(
                craft: [
                    .init(title: "Writing", hint: "Lyrics, imagery, melodies"),
                    .init(title: "Structure & Rhythm", hint: "Flow, arrangements, order of the tracks"),
                    .init(title: "Sound", hint: "Production and command of the style"),
                    .init(title: "Identity", hint: "Charisma; could anyone else have made it"),
                ],
                impression: .init(title: "Vibe", hint: "The atmosphere it puts you in")
            )
        case .comic:
            ScoreCard(
                craft: [
                    .init(title: "Story", hint: "Plot, ideas, dialogue"),
                    .init(title: "Characters", hint: "Writing and how they change"),
                    .init(title: "Art", hint: "Drawing, inks, own style"),
                    .init(title: "Color & Paneling", hint: "Mood of the palette, rhythm of the page"),
                ],
                impression: .init(title: "Impact", hint: "Pages you go back to look at again")
            )
        case .book:
            ScoreCard(
                craft: [
                    .init(title: "Story & Ideas", hint: "Plot or argument, what it is about"),
                    .init(title: "Characters", hint: "Do you believe these people, real or made up"),
                    .init(title: "Language", hint: "Voice, style, dialogue"),
                    .init(title: "Structure", hint: "Pacing, how the parts fit together"),
                ],
                impression: .init(title: "Immersion", hint: "Do you forget that you are reading")
            )
        }
    }
}
