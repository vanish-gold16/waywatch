//
//  BookDraft.swift
//  waywatch
//
//  A file that was picked but not given to any book yet: a copy of it in a temporary folder
//  and what it tells about itself
//
import Foundation
import PDFKit
import ReadiumShared
import UniformTypeIdentifiers

struct BookDraft: Identifiable {
    let folder: URL
    let fileName: String
    /// Real ones in a PDF. An EPUB has none, and there it is about one for every 1024 bytes of text
    let pageCount: Int?
    let isPDF: Bool
    let title: String
    let author: String?
    let overview: String

    var id: URL { folder }
    var file: URL { folder.appending(path: fileName) }

    /// "EPUB · 412 pages · 1.2 MB"
    var about: String {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize)?.fileSize
        let pages = pageCount.map { "\($0) page\($0 == 1 ? "" : "s")" }
        return [isPDF ? "PDF" : "EPUB", pages, size].compactMap(\.self).joined(separator: " · ")
    }

    static let types: [UTType] = [.epub, .pdf]

    static func type(of fileName: String) -> UTType? {
        let type = UTType(filenameExtension: URL(filePath: fileName).pathExtension)
        return types.first { type?.conforms(to: $0) == true }
    }
}

enum BookFileError: LocalizedError {
    case protected(by: String?)
    case locked
    case unreadable

    var errorDescription: String? {
        switch self {
        case .protected(let name):
            "The book is protected against copying\(name.map { " by \($0)" } ?? ""), and only the app of the shop it comes from can open it."
        case .locked:
            "The PDF is locked with a password. Save a copy without one and add that."
        case .unreadable:
            "The file is damaged or is not a book."
        }
    }
}

// MARK: - Bringing a file in

extension BookDraft {

    /// The picked file stays where it was
    init(copying source: URL) async throws {
        // on the same disk as the library, so the folder moves there in an instant
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        do {
            try await Self.copy(source, to: folder)
            let file = folder.appending(path: source.lastPathComponent)
            // whatever gets into the library has to open in the reader
            let isPDF = Self.type(of: file.lastPathComponent) == .pdf
            let facts = isPDF ? try await Self.pdfFacts(of: file) : nil
            let book = try await BookOpener.open(file)
            if let facts {
                try? facts.cover?.write(to: BookStore.cover(in: folder))
            } else if let cover = try? await book.coverFitting(maxSize: CGSize(width: 900, height: 900)).get() {
                try? cover.jpegData(compressionQuality: 0.85)?.write(to: BookStore.cover(in: folder))
            }
            self.folder = folder
            self.fileName = source.lastPathComponent
            self.isPDF = isPDF
            pageCount = isPDF ? facts?.pageCount : try? await book.positions().get().count.nonZero
            title = (isPDF ? facts?.title : book.metadata.title?.trimmed) ?? source.nameWithoutExtension
            author = isPDF ? facts?.author : book.metadata.authors.map(\.name).joined(separator: ", ").trimmed
            overview = isPDF ? "" : book.metadata.description?.withoutTags ?? ""
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    func discard() { try? FileManager.default.removeItem(at: folder) }

    /// A file in iCloud Drive may still have to be downloaded, and the coordinator waits for it
    @concurrent
    private static func copy(_ source: URL, to folder: URL) async throws {
        let isOutside = source.startAccessingSecurityScopedResource()
        defer { if isOutside { source.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var failure: NSError?
        var result = Result<Void, any Error>.success(())
        NSFileCoordinator().coordinate(readingItemAt: source, error: &failure) { url in
            result = Result { try FileManager.default.copyItem(at: url, to: folder.appending(path: source.lastPathComponent)) }
        }
        if let failure { throw failure }
        try result.get()
    }

    private nonisolated struct PDFFacts: Sendable {
        let pageCount: Int
        let title: String?
        let author: String?
        let cover: Data?
    }

    /// Readium loses everything but Latin letters in these two, so PDFKit is asked itself
    @concurrent
    private static func pdfFacts(of file: URL) async throws -> PDFFacts {
        guard let document = PDFDocument(url: file), document.pageCount > 0 else { throw BookFileError.unreadable }
        guard !document.isLocked else { throw BookFileError.locked }
        let title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
        let author = document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String
        let cover = document.page(at: 0)?.thumbnail(of: CGSize(width: 900, height: 900), for: .cropBox)
        return PDFFacts(pageCount: document.pageCount, title: title?.trimmed.flatMap { $0.isLeftByProgram ? nil : $0 },
                        author: author?.trimmed, cover: cover?.jpegData(compressionQuality: 0.85))
    }
}

private nonisolated extension String {

    var trimmed: String? { trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }

    /// What a program writes into a PDF when nobody has given it a title: "Microsoft Word - final2.doc"
    var isLeftByProgram: Bool {
        contains(/^(microsoft \w+ - |untitled|без имени|без названия|document ?\d*$)/.ignoresCase())
            || contains(/\.(docx?|rtf|odt|txt|indd|qxd|p65|pmd|tex|dvi|pdf|html?)$/.ignoresCase())
    }
}

extension URL {
    /// "The_Paper_Harbour.epub" -> "The Paper Harbour"
    var nameWithoutExtension: String { deletingPathExtension().lastPathComponent.replacing("_", with: " ") }
}
