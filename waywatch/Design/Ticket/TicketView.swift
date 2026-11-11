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
    
    let item: LibraryItem
    
    private var isUsed: Bool {
        item.status == .completed || item.status == .dropped
    }
    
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
            .opacity(isUsed ? 0.55 : 1)
            .saturation(item.status == .dropped ? 0.55 : 1)
            .overlay(alignment: .trailing) {
                if let stamp = item.status.stampText {
                    StampView(text: stamp, color: item.status.color)
                        .padding(.trailing, stubWidth + Waywatch.Space.x3)
                }
            }
    }
    
    @ViewBuilder
    private var mainPart: some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            Text(item.name)
                .font(Waywatch.Typography.marquee)
                .lineLimit(2)
                .textCase(.uppercase)
                .minimumScaleFactor(0.7)
            Text(meta)
                .font(Waywatch.Typography.ticketPrint)
                .tracking(1.2)
                .textCase(.uppercase)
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
            Text("No. \(item.tmdbId)")
                .font(Waywatch.Typography.ticketPrint)
                .foregroundStyle(Waywatch.Palette.textSecondary)
        }
        .frame(width: stubWidth)
    }
    
    private var meta: String {
        var parts: [String] = [item.type.title]
        if let year = item.year {
            parts.append(String(year))
        }
        if let rating = item.rating {
            parts.append("TMDB \(rating.formatted(.number.precision(.fractionLength(1)).locale(.interface)))")
        }
        
        return parts.joined(separator: " · ")
    }
    
}

#Preview("Light") {
    VStack(spacing: Waywatch.Space.x3) {
        ForEach(LibraryItem.samples) { sample in
            TicketView(item: sample)
                .frame(height: 120)
        }
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Waywatch.Palette.background)
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    VStack(spacing: Waywatch.Space.x3) {
        ForEach(LibraryItem.samples) { sample in
            TicketView(item: sample)
                .frame(height: 120)
        }
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Waywatch.Palette.background)
    .preferredColorScheme(.dark)
}
