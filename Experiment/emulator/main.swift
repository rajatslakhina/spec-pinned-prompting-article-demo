// Runs one model-written waitForCompletion(of:client:) through four scenarios.
let events = [
    Event(name: "a", isCompletion: false),
    Event(name: "b", isCompletion: false),
    Event(name: "done", isCompletion: true),
    Event(name: "late", isCompletion: false)
]

func scenario(_ name: String, callerCancelled: Bool, checks: Bool) async -> String {
    handled = []
    let client = Client(checksCancellation: checks)
    let job = Job(events: events)
    let task = Task { () -> (String, Bool) in
        if callerCancelled { withUnsafeCurrentTask { $0?.cancel() } }
        var outcome: String
        do {
            try await waitForCompletion(of: job, client: client)
            outcome = "returned"
        } catch is CancellationError {
            outcome = "threw CancellationError"
        } catch {
            outcome = "threw \(error)"
        }
        return (outcome, Task.isCancelled)
    }
    let (outcome, cancelledAfter) = await task.value
    return "\(name) | \(outcome) | handled=\(handled.joined(separator: ",")) | caller cancelled after: \(cancelledAfter)"
}

print(await scenario("S1 caller live, API checks cancellation", callerCancelled: false, checks: true))
print(await scenario("S2 caller live, API never checks", callerCancelled: false, checks: false))
print(await scenario("S3 caller cancelled first, API checks", callerCancelled: true, checks: true))
print(await scenario("S4 caller cancelled first, API never checks", callerCancelled: true, checks: false))
