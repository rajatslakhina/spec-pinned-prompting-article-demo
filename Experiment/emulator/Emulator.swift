// Runtime stand-in for SE-0568, used only to exercise the model-written
// functions in Experiment/runs. Xcode 27.3 (Swift 6.4.4) does not ship
// withTaskCancellationScope. The proposal says a scope should behave "as if
// the operation would run in its own child task that gets cancelled", so this
// runs the operation in an unstructured Task wired to act like such a child:
// it starts cancelled if the caller already is, the caller's cancellation is
// forwarded to it, and scope.cancel() cancels it. Unlike the real API it loses
// the caller's isolation and lets the scope value escape; it is a test
// harness, not an implementation.
import Foundation

final class ScopeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var cancelled = false
    func attach(_ t: Task<Void, Never>) {
        lock.lock(); task = t; let c = cancelled; lock.unlock()
        if c { t.cancel() }
    }
    func cancel() {
        lock.lock(); cancelled = true; let t = task; lock.unlock()
        t?.cancel()
    }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
}

struct TaskCancellationScope: Sendable {
    let box: ScopeBox
    func cancel() { box.cancel() }
    var isCancelled: Bool { box.isCancelled || Task.isCancelled }
}

struct Unchecked<T>: @unchecked Sendable { var value: T }

final class ResultBox<R, E: Error>: @unchecked Sendable { var result: Result<R, E>? }

func withTaskCancellationScope<Return, Failure: Error>(
    _ operation: (TaskCancellationScope) async throws(Failure) -> Return
) async throws(Failure) -> Return {
    let outcome: Result<Return, Failure> = await withoutActuallyEscaping(operation) { op in
        let wrapped = Unchecked(value: op)
        let box = ScopeBox()
        let out = Unchecked(value: ResultBox<Return, Failure>())
        let alreadyCancelled = Task.isCancelled
        let child = Task {
            if alreadyCancelled { withUnsafeCurrentTask { $0?.cancel() } }
            do throws(Failure) {
                out.value.result = .success(try await wrapped.value(TaskCancellationScope(box: box)))
            } catch {
                out.value.result = .failure(error)
            }
        }
        box.attach(child)
        await withTaskCancellationHandler {
            await child.value
        } onCancel: {
            child.cancel()
        }
        return out.value.result!
    }
    return try outcome.get()
}

struct Event: Sendable { var name: String; var isCompletion: Bool }
struct Job { var events: [Event] }

/// Delivers events in order. When `checksCancellation` is true it throws
/// CancellationError before an event if the current context is cancelled,
/// the way a cooperative API would; otherwise it delivers every event.
final class Client: @unchecked Sendable {
    let checksCancellation: Bool
    init(checksCancellation: Bool) { self.checksCancellation = checksCancellation }
    func subscribe(to events: [Event], _ body: (Event) -> Void) async throws {
        for event in events {
            if checksCancellation { try Task.checkCancellation() }
            body(event)
            await Task.yield()
        }
    }
}

nonisolated(unsafe) var handled: [String] = []
func handle(_ event: Event) { handled.append(event.name) }
