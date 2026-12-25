// From flexteam26_ag_swift's reply in the SE-0568 review thread (3 Dec 2026).
try await withTaskCancellationScope { scope in
    try job.forEachEvent { event in        // the loop lives inside an API we don't control
        if event.isCompletion { scope.cancel() }
        guard !Task.isCancelled else { return }   // later callbacks short-circuit
        handle(event)
    }
}
// Task.isCancelled is false again here — the code that runs after the job keeps going
