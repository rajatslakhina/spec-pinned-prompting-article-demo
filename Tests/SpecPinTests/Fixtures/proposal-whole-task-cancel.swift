// From SE-0568's motivation ("Cancelling the current task instead of a child task").
func waitForCompletion(of job: Job) async throws {
    try await client.subscribe(to: job.events) { event in
        if event.isCompletion {
            withUnsafeCurrentTask { $0?.cancel() }
        }
    }
}
