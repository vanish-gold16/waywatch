//
//  Theme.swift
//  waywatch
//
//  Style tokens. Backgrounds, text and materials are the system ones;
//  only the colors the system has no opinion about live here.
//  The accent (berry) is `AccentColor` in the asset catalog.
//
import SwiftUI

enum Waywatch {

    enum Palette {
        /// not started yet, so it stays quiet
        static let statusPlanned = Color.secondary
        static let statusProgress = Color.blue
        static let statusCompleted = Color.green
        static let statusOnHold = Color.orange
        static let statusDropped = Color.red

        /// Bars on the Stats screen. The order of the hues matters: neighbours in a bar
        /// stay different for color-blind eyes, so a new type goes to the end
        static func chart(_ type: MediaType) -> Color {
            switch type {
            case .movie: adaptive(light: 0x257DE0, dark: 0x338CED)
            case .show: adaptive(light: 0xF47230, dark: 0xE76624)
            case .anime: adaptive(light: 0x00B894, dark: 0x00A888)
            case .manga: adaptive(light: 0xF2A600, dark: 0xD28E05)
            case .game: adaptive(light: 0xEE7FAC, dark: 0xE24D8B)
            case .album: adaptive(light: 0x008A17, dark: 0x0AAC23)
            case .comic: adaptive(light: 0x7D23BC, dark: 0x894ABF)
            case .book: adaptive(light: 0x7C3A1F, dark: 0x8F5C17)
            }
        }

        private static func adaptive(light: Int, dark: Int) -> Color {
            Color(UIColor { traits in
                let hex = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                               blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            })
        }

        /// star next to the public rating
        static let rating = Color.yellow
    }

    /// 4pt step, named by size rather than purpose
    enum Space {
        static let x1: CGFloat = 4
        static let x2: CGFloat = 8
        static let x3: CGFloat = 12
        static let x4: CGFloat = 16
        static let x6: CGFloat = 24
    }

    enum Radius {
        /// thumbnails in lists
        static let sm: CGFloat = 8
        /// posters on shelves and on the detail screen
        static let md: CGFloat = 12
        /// widgets, the same as a section of a system list
        static let lg: CGFloat = 24
    }
}
