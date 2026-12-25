/// The mistakes the scanner looks for in code written against SE-0568.
public enum TrapRule: String, Sendable, CaseIterable {
    /// `.isCancelled` / `.cancellationReason` read on the current task's
    /// `UnsafeCurrentTask` inside a cancellation scope (SE-0568 R3).
    case instanceCancellationInScope = "instance-cancellation-in-scope"
    /// The same read on a `Task` handle (`Task { }`, `Task.detached`, a `Task`
    /// annotation). That reports the other task's own state, which may be what
    /// you meant, so it is for review.
    case taskHandleInScope = "task-handle-in-scope"
    /// The same read on a receiver the scanner can't identify (review it).
    case unknownReceiverInScope = "unknown-receiver-in-scope"
    /// `withUnsafeCurrentTask { $0?.cancel() }`: cancels the whole task (R6).
    case wholeTaskCancel = "whole-task-cancel"
    /// A `catch` of `CancellationError`, or a catch-all `catch`, inside the
    /// scope, where the scope's own stop and the caller's cancellation look
    /// the same (R2).
    case cancellationCaughtInsideScope = "cancellation-caught-inside-scope"

    public var severity: TrapSeverity {
        switch self {
        case .instanceCancellationInScope, .wholeTaskCancel: .error
        case .taskHandleInScope, .unknownReceiverInScope, .cancellationCaughtInsideScope: .review
        }
    }

    /// Card rule ids this trap comes from.
    public var specRuleIDs: [String] {
        switch self {
        case .instanceCancellationInScope, .taskHandleInScope, .unknownReceiverInScope: ["R3"]
        case .wholeTaskCancel: ["R6"]
        case .cancellationCaughtInsideScope: ["R2"]
        }
    }

    public var explanation: String {
        switch self {
        case .instanceCancellationInScope:
            "This reads cancellation from the current task's UnsafeCurrentTask, which only reports the task itself and stays false inside a cancelled scope. Use Task.isCancelled or the scope's isCancelled."
        case .taskHandleInScope:
            "This reads another Task's own cancellation. Inside a scope that is not this code's cancellation; use Task.isCancelled or the scope's isCancelled unless you meant that task."
        case .unknownReceiverInScope:
            "Inside a cancellation scope, check that this isCancelled isn't read from a Task or UnsafeCurrentTask instance, which ignores the scope."
        case .wholeTaskCancel:
            "This cancels the whole current task, which can't be undone; code that runs after it also sees the cancellation. A cancellation scope limits it to the scope."
        case .cancellationCaughtInsideScope:
            "Inside the scope, Task.isCancelled and a CancellationError look the same whether the scope stopped itself or the caller was cancelled. Check the caller after the scope ends, or tell them apart by cancellationReason."
        }
    }
}

public enum TrapSeverity: String, Sendable, Comparable {
    case review
    case error

    public static func < (lhs: TrapSeverity, rhs: TrapSeverity) -> Bool {
        lhs == .review && rhs == .error
    }
}

public struct TrapFinding: Sendable, Equatable {
    public let rule: TrapRule
    public let line: Int
    /// The receiver or pattern the finding is about, e.g. "currentTask".
    public let subject: String

    public init(rule: TrapRule, line: Int, subject: String) {
        self.rule = rule
        self.line = line
        self.subject = subject
    }

    public var severity: TrapSeverity { rule.severity }
}

/// A lexical scanner for SE-0568 cancellation traps in Swift source.
///
/// It reads tokens, not types. A receiver is the current task's instance
/// (error) only when the same file binds it from `withUnsafeCurrentTask` or an
/// `UnsafeCurrentTask` annotation; a `Task {`, `Task.detached` or `Task`
/// annotation binding is a task handle (review). Anything else it can't
/// identify inside a scope is reported for review. It skips code inside string
/// interpolations and `#/.../#` regex literals, and does not understand bare
/// `/.../` regex literals. It fails closed on empty input and on unbalanced
/// braces, parentheses, strings, regex literals or comments.
public struct TrapScanner: Sendable {
    public init() {}

    public func scan(source: String) throws(ScanError) -> [TrapFinding] {
        guard !source.unicodeScalars.allSatisfy({ $0.properties.isWhitespace }) else {
            throw .emptySource
        }
        var lexer = SwiftLexer(source)
        let tokens = try lexer.tokenize()
        var walker = Walker(tokens: tokens)
        return try walker.run()
    }
}

private struct Frame {
    enum Kind {
        case scope
        case unsafeTask
        case other
    }
    let kind: Kind
    /// The closure's named parameter, or nil when it uses `$0` (or `_`).
    let parameter: String?
    let parenDepth: Int
}

private struct Walker {
    let tokens: [Token]
    var stack: [Frame] = []
    var parenDepth = 0
    var parenLines: [Int] = []
    var pending: Frame.Kind?
    var pendingParenDepth = 0
    var unsafeTaskNames: Set<String> = []
    var taskHandleNames: Set<String> = []
    var findings: [TrapFinding] = []

    init(tokens: [Token]) {
        self.tokens = tokens
    }

    func token(_ i: Int) -> Token? {
        i >= 0 && i < tokens.count ? tokens[i] : nil
    }

    var insideScope: Bool {
        stack.contains { $0.kind == .scope }
    }

    mutating func run() throws(ScanError) -> [TrapFinding] {
        var i = 0
        while i < tokens.count {
            let current = tokens[i]
            switch current.kind {
            case .punctuation("("):
                parenDepth += 1
                parenLines.append(current.line)
            case .punctuation(")"):
                guard parenDepth > 0 else { throw .unbalancedParenthesis(line: current.line) }
                parenDepth -= 1
                parenLines.removeLast()
            case .punctuation("{"):
                openBrace(at: i)
            case .punctuation("}"):
                guard let frame = stack.popLast() else { throw .unbalancedBrace(line: current.line) }
                guard frame.parenDepth == parenDepth else {
                    throw .unbalancedParenthesis(line: current.line)
                }
            case .identifier(let name):
                handleIdentifier(name, at: i)
            default:
                if pending != nil, parenDepth == pendingParenDepth {
                    pending = nil
                }
            }
            i += 1
        }
        if let line = parenLines.first { throw .unbalancedParenthesis(line: line) }
        if !stack.isEmpty {
            throw .unbalancedBrace(line: tokens.last?.line ?? 1)
        }
        return findings
    }

    mutating func openBrace(at i: Int) {
        let kind = pending ?? .other
        pending = nil
        stack.append(Frame(kind: kind, parameter: closureParameter(after: i), parenDepth: parenDepth))
    }

    /// Reads `{ name in`, `{ (name) in`, `{ (name: Type) in`, also after a
    /// capture list or attributes (`{ [weak self] name in`, `{ @Sendable name in`);
    /// nil for `{ _ in` and for closures that use `$0`.
    func closureParameter(after brace: Int) -> String? {
        var j = brace + 1
        if token(j)?.isPunct("[") == true {
            var depth = 0
            while let t = token(j) {
                if t.isPunct("[") { depth += 1 }
                if t.isPunct("]") { depth -= 1 }
                j += 1
                if depth == 0 { break }
            }
        }
        while token(j)?.isPunct("@") == true, token(j + 1)?.identifier != nil { j += 2 }
        var first: String?
        let limit = min(tokens.count, j + 12)
        while j < limit {
            let t = tokens[j]
            if t.identifier == "in" {
                return first
            }
            if let name = t.identifier {
                if name != "_", first == nil { first = name }
            } else if !(t.isPunct("(") || t.isPunct(")") || t.isPunct(":") || t.isPunct(",")
                        || t.isPunct("?") || t.isPunct("!") || t.isPunct("<") || t.isPunct(">")
                        || t.isPunct(".") || t.isPunct("-")) {
                return nil
            }
            j += 1
        }
        return nil
    }

    mutating func handleIdentifier(_ name: String, at i: Int) {
        let line = tokens[i].line
        if pending != nil, parenDepth == pendingParenDepth {
            pending = nil
        }
        switch name {
        case "withTaskCancellationScope":
            pending = .scope
            pendingParenDepth = parenDepth
            return
        case "withUnsafeCurrentTask":
            recordBinding(before: i, into: &unsafeTaskNames)
            pending = .unsafeTask
            pendingParenDepth = parenDepth
            return
        case "Task":
            if isBindingValue(at: i), isTaskCreation(at: i) { recordBinding(before: i, into: &taskHandleNames) }
            if token(i - 1)?.isPunct(":") == true, let bound = token(i - 2)?.identifier {
                taskHandleNames.insert(bound)
            }
        case "UnsafeCurrentTask":
            if token(i - 1)?.isPunct(":") == true, let bound = token(i - 2)?.identifier {
                unsafeTaskNames.insert(bound)
            }
        case "isCancelled", "cancellationReason":
            checkCancellationRead(at: i, line: line)
        case "cancel":
            checkWholeTaskCancel(at: i, line: line)
        case "catch":
            checkCatch(at: i, line: line)
        default:
            break
        }
    }

    func isBindingValue(at i: Int) -> Bool {
        token(i - 1)?.isPunct("=") == true
    }

    func isTaskCreation(at i: Int) -> Bool {
        guard let next = token(i + 1) else { return false }
        if next.isPunct("{") || next.isPunct("(") { return true }
        return next.isPunct(".") && token(i + 2)?.identifier == "detached"
    }

    /// `let name = withUnsafeCurrentTask` / `var name = Task {`.
    func recordBinding(before i: Int, into names: inout Set<String>) {
        guard token(i - 1)?.isPunct("=") == true,
              let bound = token(i - 2)?.identifier,
              let keyword = token(i - 3)?.identifier,
              keyword == "let" || keyword == "var" else { return }
        names.insert(bound)
    }

    /// The receiver of `.member` at `i`: skips one `?` or `!` before the dot.
    func receiver(ofMemberAt i: Int) -> Token? {
        guard token(i - 1)?.isPunct(".") == true else { return nil }
        var j = i - 2
        if let t = token(j), t.isPunct("?") || t.isPunct("!") { j -= 1 }
        return token(j)
    }

    /// The kind of the innermost closure that binds `name` (`$0` belongs to
    /// the innermost closure), so an inner parameter shadows an outer one.
    func bindingKind(of name: String) -> Frame.Kind? {
        if name == "$0" {
            return stack.last?.kind
        }
        return stack.last { $0.parameter == name }?.kind
    }

    func isUnsafeTaskParameter(_ name: String) -> Bool {
        bindingKind(of: name) == .unsafeTask
    }

    func isScopeName(_ name: String) -> Bool {
        bindingKind(of: name) == .scope
    }

    /// `Task<Never, Never>.isCancelled`: a static read through a specialised type.
    func isSpecialisedTaskType(endingAt close: Int) -> Bool {
        guard token(close)?.isPunct(">") == true else { return false }
        var depth = 0
        var j = close
        while let t = token(j) {
            if t.isPunct(">") { depth += 1 }
            if t.isPunct("<") { depth -= 1 }
            if depth == 0 { return token(j - 1)?.identifier == "Task" }
            j -= 1
        }
        return false
    }

    mutating func checkCancellationRead(at i: Int, line: Int) {
        guard insideScope, let receiver = receiver(ofMemberAt: i) else { return }
        if token(i - 1)?.isPunct(".") == true, isSpecialisedTaskType(endingAt: i - 2) { return }
        guard let name = receiver.identifier else {
            findings.append(TrapFinding(rule: .unknownReceiverInScope, line: line, subject: "expression"))
            return
        }
        // `Task.isCancelled` (static, no `?` between): sees the nearest scope.
        if name == "Task", token(i - 2)?.identifier == "Task" { return }
        if isScopeName(name) { return }
        let boundByClosure = bindingKind(of: name) != nil
        if isUnsafeTaskParameter(name) || (!boundByClosure && unsafeTaskNames.contains(name)) {
            findings.append(TrapFinding(rule: .instanceCancellationInScope, line: line, subject: name))
        } else if !boundByClosure && taskHandleNames.contains(name) {
            findings.append(TrapFinding(rule: .taskHandleInScope, line: line, subject: name))
        } else {
            findings.append(TrapFinding(rule: .unknownReceiverInScope, line: line, subject: name))
        }
    }

    mutating func checkWholeTaskCancel(at i: Int, line: Int) {
        guard token(i + 1)?.isPunct("(") == true,
              let receiver = receiver(ofMemberAt: i),
              let name = receiver.identifier else { return }
        if isUnsafeTaskParameter(name) || (bindingKind(of: name) == nil && unsafeTaskNames.contains(name)) {
            findings.append(TrapFinding(rule: .wholeTaskCancel, line: line, subject: name))
        }
    }

    /// `catch is CancellationError`, `catch let e as CancellationError`, ...
    /// up to the clause's `{`. A clause with no `is`/`as` type pattern
    /// (`catch {`, `catch let error {`, `catch where flag {`) is a catch-all.
    mutating func checkCatch(at i: Int, line: Int) {
        guard insideScope else { return }
        var j = i + 1
        var typed = false
        while let t = token(j), !t.isPunct("{") {
            if t.identifier == "CancellationError" {
                findings.append(TrapFinding(rule: .cancellationCaughtInsideScope, line: line, subject: "CancellationError"))
                return
            }
            if t.identifier == "is" || t.identifier == "as" { typed = true }
            j += 1
        }
        if !typed {
            findings.append(TrapFinding(rule: .cancellationCaughtInsideScope, line: line, subject: "catch-all"))
        }
    }
}
