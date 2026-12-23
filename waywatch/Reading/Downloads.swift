//
//  Downloads.swift
//  waywatch
//
//  Brings chapters to the phone one by one. The queue works while the app is open;
//  after leaving it, the system gives about half a minute more, and the rest waits for the return
//
import Foundation
import Observation
import UIKit

@Observable
final class Downloads {

    static let shared = Downloads()

    struct Job: Equatable {
        let chapter: Chapter
        let slug: String
    }

    /// The first one is being downloaded
    private(set) var queue: [Job] = []
    /// Part of the first chapter that is already here, from 0 to 1
    private(set) var progress = 0.0
    /// Why the queue has stopped
    private(set) var failure: String?
    /// Ids of the chapters on the phone, by title
    private var saved: [String: Set<Int>] = [:]

    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var backgroundTime = UIBackgroundTaskIdentifier.invalid

    // MARK: - What is where

    func isSaved(_ chapter: Chapter, of slug: String) -> Bool { saved[slug]?.contains(chapter.id) ?? false }

    func isWaiting(_ chapter: Chapter) -> Bool { queue.contains { $0.chapter.id == chapter.id } }

    /// Files are the only truth about downloads, so they are looked through every time a title is opened
    func refresh(_ slug: String) { saved[slug] = ReadingStore.savedChapters(of: slug) }

    // MARK: - Actions

    func add(_ chapters: some Sequence<Chapter>, of slug: String) {
        for chapter in chapters where !chapter.isLocked && !isSaved(chapter, of: slug) && !isWaiting(chapter) {
            queue.append(Job(chapter: chapter, slug: slug))
        }
        start()
    }

    func cancel(_ chapter: Chapter) {
        let isFirst = queue.first?.chapter.id == chapter.id
        queue.removeAll { $0.chapter.id == chapter.id }
        if isFirst { restart() }
    }

    /// Forgets the title: it is unlinked or removed from the library
    func cancelAll(of slug: String) {
        let isFirst = queue.first?.slug == slug
        queue.removeAll { $0.slug == slug }
        saved[slug] = nil
        if isFirst { restart() }
    }

    func delete(_ chapters: some Sequence<Chapter>, of slug: String) {
        for chapter in chapters { ReadingStore.deleteSaved(chapter, of: slug) }
        refresh(slug)
    }

    // MARK: - Work

    /// Also tries again after a failure
    func start() {
        failure = nil
        guard worker == nil, !queue.isEmpty else { return }
        worker = Task { await work() }
    }

    private func restart() {
        pause()
        start()
    }

    private func pause() {
        worker?.cancel()
        worker = nil
    }

    private func work() async {
        var problem: String?
        while let job = queue.first {
            progress = 0
            do {
                try await ReadingStore.download(job.chapter, of: job.slug) { part in
                    if !Task.isCancelled { self.progress = part }
                }
                guard !Task.isCancelled else { return }
                saved[job.slug, default: []].insert(job.chapter.id)
                queue.removeAll { $0 == job }
            } catch {
                // whoever cancelled has already taken care of the queue
                guard !Task.isCancelled else { return }
                problem = "\(job.chapter.title): \(error.localizedDescription)"
                if case ReadingError.noPages = error {
                    // it won't get better, unlike the connection
                    queue.removeAll { $0 == job }
                } else {
                    // the rest would fail the same way, or the site asked to be left alone
                    break
                }
            }
        }
        failure = problem
        worker = nil
        giveBackgroundTimeBack()
    }

    // MARK: - Leaving the app

    func appDidBecomeActive() {
        giveBackgroundTimeBack()
        // a failure waits for the user
        if failure == nil { start() }
    }

    func appDidEnterBackground() {
        guard worker != nil, backgroundTime == .invalid else { return }
        backgroundTime = UIApplication.shared.beginBackgroundTask(withName: "Chapters") { [self] in
            // time is up, and an app that doesn't stop by itself gets killed
            pause()
            giveBackgroundTimeBack()
        }
    }

    private func giveBackgroundTimeBack() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }
}
