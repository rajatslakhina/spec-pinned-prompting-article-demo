// Typecheck-only stand-in for SE-0568: a subset of the accepted proposal's
// declarations (the async withTaskCancellationScope, cancel() and isCancelled).
// Xcode 27.3 (Swift 6.4.4) does not ship the API yet. Not included:
// cancel(reason:), cancellationReason, the ~Copyable return bound and
// ~Escapable; a reply using those would be reported as failing.
struct TaskCancellationScope: Sendable {
    func cancel() {}
    var isCancelled: Bool { false }
}
nonisolated(nonsending) func withTaskCancellationScope<Return, Failure: Error>(
    _ operation: nonisolated(nonsending) (TaskCancellationScope) async throws(Failure) -> Return
) async throws(Failure) -> Return { fatalError("typecheck only") }

struct Event { var isCompletion: Bool }
struct Job { var events: [Event] }
struct Client {
    func subscribe(to events: [Event], _ body: (Event) -> Void) async throws {}
}
func handle(_ event: Event) {}
