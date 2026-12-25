# SpecPin: prompting an AI pair on a Swift feature newer than the compiler

SE-0568, Task cancellation scopes (by Konrad Malawski and Franz Busch), was accepted on 15 December 2026. On Xcode 27.3 (Swift 6.4.4) a call fails with "error: cannot find 'withTaskCancellationScope' in scope" ([log](Experiment/toolchain.log)). This repo is the experiment and the small library behind my article on prompting Claude for a Swift feature the compiler can't check yet, and on testing what it writes: [Swift SE-0568: Claude Restated All Six Rules. Two Replies Still Told a Cancelled Caller 'Success'](https://medium.com/@er.rajatlakhina/swift-se-0568-claude-restated-all-six-rules-two-replies-still-told-a-cancelled-caller-success-9364ee8fdae9) on Medium.

![The demo's Runs screen on an iPhone 17 Pro Simulator: each recorded pinned reply shows "Restated 6 of 6 rules", its trap-scan result, and its scenario-S4 outcome; pinned-1 and pinned-4 are red ("returned success, handled nothing").](Demo/Screenshots/runs-pinned.png)

## What's here

- **`SpecPin`**, a Swift package with three pieces:
  - `SpecCard` and `PromptAssembler`: copy a proposal's passages with ids ("R1") and build the pinned prompt: passages first, "restate each rule by id", then the task. `SpecCard.reviewEntry()` prints the same passages as a REVIEW.md section.
  - `RestatementCheck`: checks that a reply restates every rule once before its first code block (plain, bulleted, numbered or bold ids), with at least one listed term from each of the rule's key-term groups (at the start of a word, any case, with the endings s, es, d, ed or ing allowed). It flags missing, repeated and unknown ids and throws on an empty reply.
  - `TrapScanner`: a lexical scanner for SE-0568 mistakes. Errors: reading `isCancelled` or `cancellationReason` from the current task's `UnsafeCurrentTask` inside a scope (R3), and `withUnsafeCurrentTask { $0?.cancel() }` (R6). Review notes: the same read on a `Task` handle or an unknown receiver, and a `catch` of `CancellationError` or a catch-all (`catch {`, `catch let error {`, any clause without `is`/`as`) inside a scope.
- **`Experiment/`**: the two prompts; the runner the recorded batch used (`run-recorded.sh`); ten recorded replies from `claude-sonnet-5-6` (five cold, five pinned) with their JSON metadata; a trial batch of six in `Experiment/exploratory/`; a typecheck stub with a subset of the proposal's declared API; and an emulator that runs each reply through four scenarios.
- **`Demo.xcodeproj`**: a SwiftUI app that runs `RestatementCheck` and `TrapScanner` live over the ten recorded replies. Each reply's S4 outcome is read from `Experiment/scenarios.log`.

Requirements: tested only with Swift 6.4.4 (Xcode 27.3, the version CI selects); the manifest declares tools version 6.0 and iOS 17 / macOS 14, but no older toolchain was tried.

```swift
import SpecPin

let prompt = try PromptAssembler.pinnedPrompt(
    card: .se0568,
    sourceName: "the accepted Swift Evolution proposal SE-0568",
    task: "Write waitForCompletion(of:client:) ... After the restatement, reply with one Swift code block."
)
let report = try RestatementCheck.check(reply: modelReply, against: .se0568)
let findings = try TrapScanner().scan(source: codeFromTheReply)
```

`SpecCard.se0568` is the card the runs used. R1, R3 and R4 are whole sentences from the proposal; R2 and R5 are parts of a sentence; R6 is a fragment from its Motivation section after a lead-in of mine. The card leaves out the API's declaration, and all five pinned replies said they were assuming the signature, so a new card should include it.

## What the experiment found

The task combines the proposal's own `waitForCompletion(of:)` example with flexteam26_ag_swift's event-loop sketch from the review thread. Both prompts are in [`Experiment/`](Experiment/). Besides the passages, they differ in two ways: the cold one ends "Reply with only one Swift code block, no prose", and the pinned one says the proposal is newer than the model's training data.

| Recorded batch | Cold (task only) | Pinned (passages, restate first) |
|---|---|---|
| Replies with code | 3 of 5 | 5 of 5 |
| Restated all six rules (RestatementCheck) | n/a | 5 of 5 |
| Typechecks against a stub of the proposal's declared API | 3 of 3 | 5 of 5 |
| Read `isCancelled` from a task instance | 0 of 3 | 0 of 5 |
| S4: caller cancelled first, API never checks: returned success | 2 of 3 | 2 of 5 |

S1 to S3 (caller live with or without a cooperative API, and caller cancelled with a cooperative API) passed for all eight replies with code. In S4 every reply with code skipped every event; the difference is that pinned-1, pinned-4, cold-2 and cold-3 then returned normally instead of throwing `CancellationError`. pinned-1's comment says "Cancellation before completion, and other errors, still propagate.", pinned-4's says "Caller cancellation is still rethrown." and cold-2's says "Cancellation of the caller's task still propagates." S4 never reaches those catch clauses. Whether a pre-cancelled caller should get an error was left open by the task, so treating S4 as a failure is my judgement; the comments contradicting the code is the review comment.

Emulator blind spot: R3 and R6 traps behave like scope reads and scope cancels inside it, because there the current task is the scope; `TrapScanner` covers them instead.

The trap scanner found no errors in any reply. Review notes: pinned-1, 2, 3 and 5, each for a `catch is CancellationError` inside the scope (unrelated to the S4 result).

A trial batch of six (three cold, three pinned) with the same task, card text and flags ran first, from an inline loop; I then moved the runner into a script and recorded the five-per-arm batch above, which every number in the table comes from. Each trial reply used 40 more input tokens than its recorded counterpart, most likely from the different runner environment in Claude Code's system prompt. In the trial, all four replies with code threw in S4, including the one cold reply (see [`Experiment/exploratory/`](Experiment/exploratory/)). Trial plus recorded batch, S4 returned success: 2/8 pinned, 2/4 cold.

No arm had the passages without the restatement, so its effect on the code is unmeasured.

Logs: [`Experiment/scenarios.log`](Experiment/scenarios.log), [`Experiment/typecheck.log`](Experiment/typecheck.log). `ExperimentLogTests` pins both batches' typecheck results and S1 to S4 outcomes, that every saved reply matches its JSON, and the cost figures against them and the run JSON; `RestatementCheckTests` and `TrapScannerTests` pin the restatement and scanner rows.

## How to run it

1. Clone the repo and open `Demo.xcodeproj` in Xcode 27.3.
2. Pick an iPhone Simulator and press Run. The package is a local reference in the same repo, so there's nothing else to fetch.

Library tests: `swift test`. To use the package in your project:

```swift
.package(url: "https://github.com/rajatslakhina/spec-pinned-prompting-article-demo.git", from: "1.0.0")
```

To scan your own sources, run the opt-in test. It reports error findings and files it can't lex as failures, prints review notes, and skips `.build`, `build` and `DerivedData`: `SPECPIN_SCAN_DIR=/path/to/Sources swift test --filter ScanYourSources`.

To reproduce the experiment's numbers: `Scripts/typecheck-replies.sh` and `Scripts/run-scenarios.sh`. **`run-scenarios.sh` compiles and runs model-written code on your Mac.** Read each reply first. The script runs every binary under `sandbox-exec` with network access denied and file writes allowed only in your per-user temp directory, and kills it after 30 seconds. Reads of your home directory and IPC to other processes are not blocked, so a hostile reply could leak data or get an unsandboxed process to write files or use the network: for replies you haven't read, use a throwaway VM.

To record new replies with your own Claude Code login: `Scripts/run-experiment.sh 5 claude-sonnet-5-6`. It costs real tokens (the recorded ten cost about $0.25), allows at most 10 per arm, runs from an empty temp directory, records `claude --version`, and writes to `Experiment/new-runs/<timestamp>/` without touching the recorded replies. Point the two scripts above at that directory to check them.

## Questions you might have

**Why quote the rules instead of letting the agent search?** Search gets you whatever page it finds. With no tools available, the cold replies still reached for them: in the trial, two tried to fetch the proposal, and in the recorded batch one searched the installed toolchains. Quoting puts the accepted text in front of the model and gives each rule an id you can check.

**Can I apply this to my own codebase?** Write a `SpecCard` for the feature (a handful of exactly copied passages with key terms, plus the declaration), build the prompt with `pinnedPrompt`, run `RestatementCheck` on the reply, and write a scenario test for the rule that matters most. If your team's agents read a REVIEW.md or a skill, paste `reviewEntry()` there (this step wasn't tested here). Pass `claimNewerThanTraining: false` once the feature ships.

**I'm one developer. What's the least I can do?** Copy the prompt shape from `Experiment/pinned.txt` with your own passages and add one test like S4 for your feature; the package is optional.

**What does it cost?** Per reply, at list price from each reply's metadata: $0.029 pinned, $0.021 cold (that average counts all five cold replies). The trial cost $0.11, so $0.36 in all. Writing the card means choosing and copying the passages; I didn't time it.

**Has it been used on a real app or team?** Not yet. This is one experiment with one model.

**What does it NOT guarantee?**
- Ten replies (plus the trial six) from one model on one task are an anecdote, not a benchmark, and the prompts differ in more than the passages.
- The emulator runs the operation in an unstructured task wired to act like the cancelled child task the proposal compares a scope to. It loses the caller's isolation, is not the real runtime, and can't catch the R3 or R6 traps. The typecheck stub declares only part of the API, with `TaskCancellationScope` as a plain struct, not `~Escapable`.
- `TrapScanner` reads tokens, not types. It treats `Task.` and `Task<...>.` as static reads and doesn't track `if let`/`guard let` rebinding of the unsafe task (`withUnsafeCurrentTask { if let t = $0 { t.cancel() } }` is missed, and a read through such a name is only a review note). It skips code inside string interpolations and `#/.../#` regex literals, doesn't understand bare `/.../` regex literals, and throws on a file it can't lex.
- `RestatementCheck` catches a skipped rule or a missing key term. It can't tell a subtly wrong paraphrase from a right one ("never needs to check" still contains "check"), and an unlisted synonym counts as missing.
- `SpecCard.se0568` is sample data for the demo and tests. It is not an API to depend on across versions.

**Does it work with other models or languages?** `run-experiment.sh` takes a model name, but only Sonnet 5.6 was run (through Claude Code 2.1.351, per `claude --version` at the time; the recorded JSON predates the version field). The scanner and the card are Swift-specific.

**Did any data leave the machine?** The prompts went to Anthropic's API through Claude Code, together with Claude Code's own system prompt, which describes the environment (platform, working directory). The recorded runs ran from a scratch directory that held only the prompt files and the runner script; no project code was sent. The saved JSON drops each reply's session id and credential expiry.

## Verification

Verification for each tagged release is in its release notes.

## Sources

- [SE-0568: Task cancellation scopes (proposal)](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0568-task-cancellation-scopes.md)
- [SE-0568 review thread](https://forums.swift.org/t/se-0568-task-cancellation-scopes/90920), including [flexteam26_ag_swift's reply of 3 December](https://forums.swift.org/t/se-0568-task-cancellation-scopes/90920/5)
- [Acceptance post](https://forums.swift.org/t/accepted-se-0568-task-cancellation-scopes/91740)

MIT License.
