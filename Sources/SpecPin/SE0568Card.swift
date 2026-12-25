extension SpecCard {
    /// Sample card: six passages of SE-0568 (Task cancellation scopes, by Konrad
    /// Malawski and Franz Busch), copied from the accepted proposal. R1, R3 and
    /// R4 are whole sentences; R2 and R5 are parts of a sentence; R6 is a
    /// fragment from the Motivation section after a lead-in of my own. This is
    /// the card the recorded runs used. It is sample data for the demo and the
    /// tests, not part of the API you should depend on across versions.
    ///
    /// Source: https://github.com/swiftlang/swift-evolution/blob/main/proposals/0568-task-cancellation-scopes.md
    public static let se0568: SpecCard = {
        let rules = [
            SpecRule(
                id: "R1",
                quote: "Cancelling the scope has the same effect as cancelling a task, but only for the code that runs inside the scope.",
                keyTerms: [["scope"], ["only", "limited", "just", "confined", "contained"]]
            ),
            SpecRule(
                id: "R2",
                quote: "`Task.isCancelled`, `Task.cancellationReason` and `Task.checkCancellation()` report the cancellation of the nearest enclosing scope",
                keyTerms: [["Task.isCancelled", "static"], ["nearest", "closest", "innermost"]]
            ),
            SpecRule(
                id: "R3",
                quote: "Instance properties and methods declared on `Task` and `UnsafeCurrentTask`, such as `isCancelled` and `cancellationReason`, only report whether the task itself is cancelled. They don't take cancellation scopes or shields into account.",
                keyTerms: [["instance", "UnsafeCurrentTask"], ["only", "ignore", "don't", "do not"]]
            ),
            SpecRule(
                id: "R4",
                quote: "`withTaskCancellationScope` always runs the operation, even if the task or an outer scope is already cancelled. Similar to `withDeadline` it is up to the operation to check for cancellation.",
                keyTerms: [["always", "even if", "even when"], ["check"]]
            ),
            SpecRule(
                id: "R5",
                quote: "cancellation never propagates up from a child task to its parent or from a cancellation scope to any enclosing scope or task.",
                keyTerms: [["never"], ["up", "upward", "upwards", "parent", "enclosing"]]
            ),
            SpecRule(
                id: "R6",
                quote: "is only correct if nothing else runs in the task after the operation, since cancelling a task can't be undone.",
                paraphrase: "Cancelling the current task with `withUnsafeCurrentTask { $0?.cancel() }`",
                keyTerms: [["withUnsafeCurrentTask", "current task"], ["undone", "irreversible", "permanent"]]
            )
        ]
        // The rules above are fixed and valid; a failure here is a programming error
        // caught by `SpecCardTests`.
        do {
            return try SpecCard(
                proposal: "SE-0568",
                title: "Task cancellation scopes",
                sourceURL: "https://github.com/swiftlang/swift-evolution/blob/main/proposals/0568-task-cancellation-scopes.md",
                rules: rules
            )
        } catch {
            preconditionFailure("SE-0568 sample card is invalid: \(error)")
        }
    }()
}
