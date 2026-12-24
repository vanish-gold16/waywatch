//
//  DownloadQueue.swift
//  waywatch
//
//  Does its jobs one by one while the app is open, and asks the system for time to go on
//  after the user leaves. Whatever is left waits for the next opening of the app
//
import Foundation
import Observation
import UIKit

/// Trying again won't help
protocol LastingError: Error {}

@Observable
final class DownloadQueue<Job: Codable & Equatable> {

    typealias Work = (_ job: Job, _ report: @escaping (Double) -> Void) async throws -> Void

    /// The first one is being done
    private(set) var jobs: [Job] = []
    /// Part of the first job that is behind, from 0 to 1
    private(set) var progress = 0.0
    /// Why the queue has stopped
    private(set) var failure: String?

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let title: (Job) -> String
    @ObservationIgnored private let work: Work

    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var backgroundTime = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private let longWork: LongWork
    /// for the progress shown by the system: the jobs already done since the last start
    @ObservationIgnored private var doneCount = 0

    /// The action is what the system calls the whole work while the app is away
    init(name: String, action: String = "Downloading", title: @escaping (Job) -> String, work: @escaping Work) {
        self.title = title
        self.work = work
        longWork = LongWork(name: name, action: action)
        file = URL.applicationSupportDirectory.appending(path: "Downloads/\(name).json")
        if let data = try? Data(contentsOf: file) { jobs = (try? JSONDecoder().decode([Job].self, from: data)) ?? [] }
    }

    // MARK: - Actions

    func add(_ new: [Job]) {
        guard !new.isEmpty else { return }
        jobs += new
        remember()
        start()
    }

    func remove(where isUnwanted: (Job) -> Bool) {
        let isFirst = jobs.first.map(isUnwanted) ?? false
        jobs.removeAll(where: isUnwanted)
        remember()
        if isFirst {
            pause()
            start()
        }
    }

    /// Also tries again after a failure
    func start() {
        failure = nil
        guard worker == nil, let first = jobs.first else { return }
        doneCount = 0
        worker = Task { await run() }
        longWork.begin(title: title(first)) { [weak self] in self?.pause() }
    }

    private func pause() {
        worker?.cancel()
        worker = nil
        longWork.end(success: false)
    }

    // MARK: - Work

    private func run() async {
        var problem: String?
        while let job = jobs.first {
            progress = 0
            longWork.report(0, title: title(job))
            do {
                try await work(job) { [weak self] part in
                    guard let self, !Task.isCancelled else { return }
                    progress = part
                    longWork.report((Double(doneCount) + part) / Double(doneCount + jobs.count), title: title(job))
                }
                guard !Task.isCancelled else { return }
                jobs.removeAll { $0 == job }
                doneCount += 1
                remember()
            } catch {
                // whoever cancelled has already taken care of the queue
                guard !Task.isCancelled else { return }
                problem = "\(title(job)): \(error.localizedDescription)"
                // the rest would fail the same way, or the site asked to be left alone
                guard error is any LastingError else { break }
                jobs.removeAll { $0 == job }
                remember()
            }
        }
        failure = problem
        worker = nil
        longWork.end(success: problem == nil)
        giveBackgroundTimeBack()
    }

    private func remember() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(jobs).write(to: file, options: .atomic)
    }

    // MARK: - Leaving the app

    func appDidBecomeActive() {
        giveBackgroundTimeBack()
        // a failure waits for the user
        if failure == nil { start() }
    }

    /// Half a minute is always given, however busy the system is
    func appDidEnterBackground() {
        guard worker != nil, backgroundTime == .invalid else { return }
        backgroundTime = UIApplication.shared.beginBackgroundTask(withName: "Downloads") { [weak self] in
            guard let self else { return }
            // time is up, and an app that doesn't stop by itself gets killed
            if !longWork.isRunning { pause() }
            giveBackgroundTimeBack()
        }
    }

    private func giveBackgroundTimeBack() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }
}
