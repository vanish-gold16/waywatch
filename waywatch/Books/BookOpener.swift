//
//  BookOpener.swift
//  waywatch
//
//  Opens an EPUB or a PDF with Readium, https://github.com/readium/swift-toolkit
//
import Foundation
import ReadiumShared
import ReadiumStreamer

enum BookOpener {

    /// Only for what a book itself takes from the internet, and such a site has no need for the name of the app
    private static let http = DefaultHTTPClient(userAgent: Guest.usualName)
    private static let retriever = AssetRetriever(httpClient: http)
    private static let opener = PublicationOpener(
        parser: DefaultPublicationParser(httpClient: http, assetRetriever: retriever, pdfFactory: DefaultPDFDocumentFactory())
    )

    static func open(_ url: URL) async throws -> Publication {
        guard let file = FileURL(url: url), let asset = try? await retriever.retrieve(url: file).get() else {
            throw BookFileError.unreadable
        }
        guard let book = try? await opener.open(asset: asset, allowUserInteraction: false).get() else {
            throw BookFileError.unreadable
        }
        try book.checkProtection()
        return book
    }
}

private extension Publication {

    /// Protection against copying is never broken here, only recognized. Readium knows Adobe and LCP by
    /// themselves; Apple's and the others show only in chapters that are encrypted. Encrypted fonts
    /// alone lock nothing, many free books have them
    func checkProtection() throws {
        if isRestricted {
            throw BookFileError.protected(by: protectionScheme == .adept ? "Adobe" : protectionScheme == .lcp ? "LCP" : nil)
        }
        if readingOrder.contains(where: { $0.properties.encryption != nil }) { throw BookFileError.protected(by: nil) }
    }
}
