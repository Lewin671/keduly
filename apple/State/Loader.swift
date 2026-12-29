import Foundation
import Observation

/// Runs a load and keeps its last good result. A failure keeps what is on screen.
@MainActor
@Observable
final class Loader<Value: Sendable> {
    var value: Value?
    var failed = false

    func load(_ model: AppModel, _ operation: @Sendable (APIClient) async throws -> Value) async {
        do {
            value = try await operation(model.api)
            failed = false
            model.noteReach(true)
        } catch is CancellationError {
        } catch APIError.unauthenticated {
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            if let error = error as? APIError, error == .network || error == .timeout { model.noteReach(false) }
        }
    }
}
