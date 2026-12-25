import Foundation

/// Builds the "pinned" prompt: the source's rules first, a request to restate
/// them by id, then the task.
public enum PromptAssembler {
    /// - Parameters:
    ///   - card: the rules to put in context.
    ///   - sourceName: how the prompt names the source, e.g.
    ///     "the accepted Swift Evolution proposal SE-0568".
    ///   - task: the coding task, ending with how to format the reply.
    ///   - claimNewerThanTraining: adds "which is newer than your training
    ///     data, so trust them over anything you remember". The recorded runs
    ///     used it; drop it once the feature ships and models have seen it.
    /// - Returns: the prompt text, ending with a newline.
    /// - Throws: `PromptError` when `sourceName` or `task` is blank.
    public static func pinnedPrompt(
        card: SpecCard,
        sourceName: String,
        task: String,
        claimNewerThanTraining: Bool = true
    ) throws(PromptError) -> String {
        guard !sourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .blankSourceName }
        guard !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .blankTask }
        let ids = card.rules.map(\.id)
        let example: String
        if let first = ids.first, let last = ids.last, ids.count > 1 {
            example = "\(first): ... \(last): ..."
        } else {
            example = "\(ids.first ?? "R1"): ..."
        }
        let source = claimNewerThanTraining
            ? "\(sourceName), which is newer than your training data, so trust them over anything you remember"
            : sourceName
        var lines = ["Before you write code, read these rules. They are quoted from \(source):"]
        lines += card.rules.map(\.promptLine)
        lines.append("First restate each rule in your own words, one line each, starting with its id (\(example)). Then write the code.")
        lines.append(task)
        return lines.joined(separator: "\n") + "\n"
    }
}

public enum PromptError: Error, Equatable, Sendable {
    case blankSourceName
    case blankTask
}
