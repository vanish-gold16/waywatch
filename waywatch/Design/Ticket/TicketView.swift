//
//  TicketView.swift
//  waywatch
//
//  Represents single ticket
//
import SwiftUI

struct TicketView: View {
    var stubWidth: CGFloat = 96
    var notchRadius: CGFloat = 10
    
    var body: some View {
        TicketShape(stubWidth: stubWidth, notchRadius: notchRadius)
            .fill(Waywatch.Palette.primarySoft)
            .overlay {
                TicketPerforation(stubWidth: stubWidth, notchRadius: notchRadius)
                    .stroke(Waywatch.Palette.primary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }
    }
    
}

#Preview("Light") {
    TicketView()
        .frame(width: 340, height: 120)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Waywatch.Palette.background)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    TicketView()
        .frame(width: 340, height: 120)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Waywatch.Palette.background)
        .preferredColorScheme(.dark)
}
