import Foundation

/// The session retains even an obsolete request until its worker has actually
/// returned. Cancelling a view task only signals cancellation to a file operation.
@MainActor
final class FileOperations {
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private(set) var closed = false

    nonisolated init() {}

    func submit(_ body: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        guard !closed else { return nil }
        let id = UUID()
        let task = Task {
            defer { tasks[id] = nil }
            guard !Task.isCancelled else { return }
            await body()
        }
        tasks[id] = task
        return task
    }

    /// Bridge a SwiftUI task's lifetime to the same set of outstanding jobs.
    func run(_ body: @escaping @MainActor () async -> Void) async {
        guard !Task.isCancelled, let task = submit(body) else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func close() -> [Task<Void, Never>] {
        closed = true
        let pending = Array(tasks.values)
        for task in pending { task.cancel() }
        return pending
    }
}
