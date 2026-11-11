//
//  LibraryView.swift
//  waywatch
//
//  Represents user's library with all statuses
//
import SwiftData
import SwiftUI

struct LibraryView: View {
    
    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]
    
    @State private var onFull: LibraryItem?
    
    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView("Your library is empty", systemImage: "magnifyingglass", description: Text("Try searching media"))
            } else {
                ScrollView {
                    LazyVStack(spacing: Waywatch.Space.x3) {
                        ForEach(items) { item in
                            TicketView(item: item)
                                .frame(height: 120)
                                .onTapGesture {
                                    onFull = item
                                }
                        }
                    }
                    .padding(.horizontal, Waywatch.gutter)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Waywatch.Palette.background)
        .sheet(item: $onFull) { item in
            LibraryItemSheet(item: item)
                .presentationDragIndicator(.visible)
                .presentationDetents([.medium, .large])
        }
    }
    
}

#Preview("Light") {
    VStack {
        LibraryView()
    }
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    VStack {
        LibraryView()
    }
    .preferredColorScheme(.dark)
}
