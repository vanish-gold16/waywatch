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
    }
}
