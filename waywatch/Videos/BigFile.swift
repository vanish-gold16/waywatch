//
//  BigFile.swift
//  waywatch
//
//  Copies a file of many gigabytes: tells how far it is and can be stopped halfway
//
import Foundation

nonisolated enum BigFile {

    private static let portion = 16 << 20

    /// Leaves nothing behind when it doesn't work out
    static func copy(_ source: URL, to place: URL, report: (Double) -> Void) async throws {
        do {
            if try await share(source, with: place) { return }
            guard FileManager.default.createFile(atPath: place.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let input = try FileHandle(forReadingFrom: source), output = try FileHandle(forWritingTo: place)
            defer {
                try? input.close()
                try? output.close()
            }
            var done = 0
            while case let count = try await move(from: input, to: output), count > 0 {
                try Task.checkCancellation()
                done += count
                report(min(Double(done) / Double(max(size, 1)), 1))
            }
        } catch {
            try? FileManager.default.removeItem(at: place)
            throw error
        }
    }

    /// On the same disk a copy is ready at once and takes no space, until one of the two files is changed.
    /// Before that the coordinator waits for a file that is still in iCloud. False means a disk of its own
    @concurrent
    private static func share(_ source: URL, with place: URL) async throws -> Bool {
        nonisolated(unsafe) let coordinator = NSFileCoordinator()
        return try await withTaskCancellationHandler {
            var failure: NSError?
            var isShared = false
            coordinator.coordinate(readingItemAt: source, error: &failure) { url in
                isShared = clonefile(url.path, place.path, 0) == 0
            }
            try Task.checkCancellation()
            if let failure { throw failure }
            return isShared
        } onCancel: {
            coordinator.cancel()
        }
    }

    @concurrent
    private static func move(from input: FileHandle, to output: FileHandle) async throws -> Int {
        guard let data = try input.read(upToCount: portion) else { return 0 }
        try output.write(contentsOf: data)
        return data.count
    }
}
