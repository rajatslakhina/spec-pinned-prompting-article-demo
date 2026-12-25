// Hand-written sample of the trap the SE-0568 review thread warns about.
func waitForCompletion(of job: Job) async throws {
    let currentTask = withUnsafeCurrentTask { $0 }
    try await withTaskCancellationScope { scope in
        try await client.subscribe(to: job.events) { event in
            if event.isCompletion { scope.cancel() }
            guard currentTask?.isCancelled != true else { return }
            handle(event)
        }
    }
}
