//
//  LongWork.swift
//  waywatch
//
//  Work the user has started and that goes on after they leave the app. The system shows its
//  progress and a button to stop it. It may also refuse: then there is only the half a minute
//  every app gets, see `DownloadQueue`
//
import BackgroundTasks
import Foundation

final class LongWork {

    private let name: String
    /// "Downloading"
    private let action: String
    private var task: BGContinuedProcessingTask?
    private var request: String?
    private var stop: () -> Void = {}

    var isRunning: Bool { task != nil }

    init(name: String, action: String) {
        self.name = name
        self.action = action
    }

    func begin(title: String, stop: @escaping () -> Void) {
        guard request == nil, let app = Bundle.main.bundleIdentifier else { return }
        // a handler can be registered only once for each name, so every start has its own;
        // Info.plist allows all of them with "<app>.downloads.*"
        let id = "\(app).downloads.\(name)-\(UUID().uuidString)"
        self.stop = stop
        let isAllowed = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, let task = task as? BGContinuedProcessingTask, self.request == id else {
                    // finished before the system got to it
                    task.setTaskCompleted(success: true)
                    return
                }
                self.run(task)
            }
        }
        guard isAllowed else { return }
        request = id
        let wish = BGContinuedProcessingTaskRequest(identifier: id, title: action, subtitle: title)
        do {
            try BGTaskScheduler.shared.submit(wish)
        } catch {
            request = nil
        }
    }

    private func run(_ task: BGContinuedProcessingTask) {
        self.task = task
        task.progress.totalUnitCount = 1000
        task.expirationHandler = { [weak self] in
            Task { @MainActor in self?.stop() }
        }
    }

    /// The system stops a work that seems to stand still
    func report(_ part: Double, title: String) {
        guard let task else { return }
        task.progress.completedUnitCount = Int64(part * 1000)
        if task.subtitle != title { task.updateTitle(action, subtitle: title) }
    }

    func end(success: Bool) {
        task?.setTaskCompleted(success: success)
        task = nil
        if let request { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: request) }
        request = nil
    }
}
