import Foundation

/// The session retains even an obsolete request until its worker has actually
/// returned. Cancelling a view task only signals cancellation to a file operation.
@MainActor
final class FileOperations {
    // The limit covers both queued and running work. Cancelled operations
    // keep their slot until they return and release their captures.
    static let limit = 8
    static let busy = "Other file operations are still finishing. Try again shortly."
    var acceptsWork: Bool { !closed && tasks.count < Self.limit }

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private(set) var closed = false

    nonisolated init() {}

    func submit(_ body: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        guard acceptsWork else { return nil }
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
    func run(_ body: @escaping @MainActor () async -> Void) async -> Bool {
        guard !Task.isCancelled, let task = submit(body) else { return false }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        return true
    }

    func close() -> [Task<Void, Never>] {
        closed = true
        let pending = Array(tasks.values)
        for task in pending { task.cancel() }
        return pending
    }
}
