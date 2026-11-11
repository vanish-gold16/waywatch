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
            .overlay {
                HStack(spacing: 0) {
                    mainPart
                    stubPart
                }
                .foregroundStyle(Waywatch.Palette.textPrimary)
            }
    }
    
    @ViewBuilder
    private var mainPart: some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            Text("DUNE: PART TWO")
                .font(Waywatch.Typography.marquee)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text("FILM · 2024 · 2H 46M")
                .font(Waywatch.Typography.ticketPrint)
                .tracking(1.2)
                .foregroundStyle(Waywatch.Palette.textSecondary)
        }
        .padding(.horizontal, Waywatch.Space.x4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    @ViewBuilder
    private var stubPart: some View {
        VStack(spacing: Waywatch.Space.x1) {
            Text("Admit One")
                .font(Waywatch.Typography.ticketPrint)
                .tracking(1.2)
                .textCase(.uppercase)
            Text("No. 693134")
                .font(Waywatch.Typography.ticketPrint)
                .foregroundStyle(Waywatch.Palette.textSecondary)
        }
        .frame(width: stubWidth)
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
