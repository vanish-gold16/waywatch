//
//  ContentsView.swift
//  waywatch
//
//  The contents of an open book
//
import SwiftUI

struct ContentsView: View {

    let book: OpenBook

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = book.chapter(at: book.position)?.id
        NavigationStack {
            ScrollViewReader { proxy in
                List(book.chapters) { chapter in
                    Button {
                        book.open(chapter)
                        dismiss()
                    } label: {
                        row(for: chapter, isCurrent: chapter.id == current)
                    }
                    .buttonStyle(.plain)
                }
                .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
            }
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
    }

    private func row(for chapter: OpenBook.Chapter, isCurrent: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(chapter.title)
                .fontWeight(isCurrent ? .semibold : .regular)
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .padding(.leading, CGFloat(chapter.level) * Waywatch.Space.x4)
            Spacer()
            if let start = chapter.start, book.progress.pageCount > 0 {
                Text("\(book.progress.page(at: start) + 1)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
