//
//  StampView.swift
//  waywatch
//
//  Created by Vanya on 11.11.2026.
//
import SwiftUI

struct StampView: View {
    let text: String
    let color: Color
    
    var body: some View {
        Text(text)
            .font(Waywatch.Typography.stamp)
            .tracking(1)
            .foregroundStyle(color)
            .padding(.horizontal, Waywatch.Space.x2)
            .padding(.vertical, 2)
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(color, lineWidth: 2.5)
            }
            .rotationEffect(.degrees(-8))
            .opacity(0.85)
    }
    
}

#Preview("Light") {
    VStack(spacing: Waywatch.Space.x6) {
        ForEach(LibraryStatus.allCases, id: \.self) { status in
            if let text = status.stampText {
                StampView(text: text, color: status.color)
            }
        }
    }
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    VStack(spacing: Waywatch.Space.x6) {
        ForEach(LibraryStatus.allCases, id: \.self) { status in
            if let text = status.stampText {
                StampView(text: text, color: status.color)
            }
        }
    }
    .preferredColorScheme(.dark)
}
