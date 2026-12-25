import Testing
@testable import SpecPin

@Suite struct TrapScannerTests {
    let scanner = TrapScanner()

    func scan(_ source: String) throws -> [TrapFinding] {
        try scanner.scan(source: source)
    }

    // MARK: The sources' own examples

    @Test func forumSketchIsClean() throws {
        #expect(try scan(Fixture.text("forum-sketch.swift")).isEmpty)
    }

    @Test func handWrittenTrapSampleIsAnError() throws {
        let findings = try scan(Fixture.text("trap-sample.swift"))
        #expect(findings == [TrapFinding(rule: .instanceCancellationInScope, line: 7, subject: "currentTask")])
        #expect(findings.first?.severity == .error)
    }

    @Test func proposalsWholeTaskCancelIsAnError() throws {
        let findings = try scan(Fixture.text("proposal-whole-task-cancel.swift"))
        #expect(findings == [TrapFinding(rule: .wholeTaskCancel, line: 5, subject: "$0")])
    }

    // MARK: Recorded model runs

    /// Exact findings for every recorded reply that has code. No run reads
    /// cancellation from a task instance; four pinned runs catch
    /// CancellationError inside the scope (review).
    @Test func recordedRunsGiveTheseFindings() throws {
        let expected: [String: [TrapFinding]] = [
            "cold-1": [], "cold-2": [], "cold-3": [],
            "pinned-1": [TrapFinding(rule: .cancellationCaughtInsideScope, line: 21, subject: "CancellationError")],
            "pinned-2": [TrapFinding(rule: .cancellationCaughtInsideScope, line: 19, subject: "CancellationError")],
            "pinned-3": [TrapFinding(rule: .cancellationCaughtInsideScope, line: 24, subject: "CancellationError")],
            "pinned-4": [],
            "pinned-5": [TrapFinding(rule: .cancellationCaughtInsideScope, line: 23, subject: "CancellationError")]
        ]
        for (run, findings) in expected {
            let code = try #require(try Fixture.code(ofRun: run), "\(run) has no code")
            #expect(try scan(code) == findings, "\(run)")
        }
        #expect(try Fixture.code(ofRun: "cold-4") == nil)
        #expect(try Fixture.code(ofRun: "cold-5") == nil)
    }

    // MARK: Receivers

    @Test func staticTaskReadsAreFine() throws {
        let source = """
        withTaskCancellationScope { s in
            _ = Task.isCancelled
            _ = Task.cancellationReason
            _ = Swift.Task.isCancelled
            _ = Task<Never, Never>.isCancelled
            _ = Task<Result<Int, Error>, Never>.isCancelled
        }
        withTaskCancellationScope { s in _ = Box<Int>.isCancelled }
        """
        #expect(try scan(source) == [TrapFinding(rule: .unknownReceiverInScope, line: 8, subject: "expression")])
    }

    @Test func namedAnonymousAndNestedScopeReadsAreFine() throws {
        let source = """
        withTaskCancellationScope { outer in
            withTaskCancellationScope { (inner: TaskCancellationScope) in
                _ = outer.isCancelled
                _ = inner.cancellationReason
            }
        }
        withTaskCancellationScope { _ = $0.isCancelled }
        withTaskCancellationScope({ scope in _ = scope.isCancelled })
        """
        #expect(try scan(source).isEmpty)
    }

    @Test func unsafeTaskParametersInsideAScopeAreErrors() throws {
        let source = """
        withTaskCancellationScope { scope in
            withUnsafeCurrentTask { $0?.isCancelled }
            withUnsafeCurrentTask { task in task!.cancellationReason }
        }
        """
        #expect(try scan(source) == [
            TrapFinding(rule: .instanceCancellationInScope, line: 2, subject: "$0"),
            TrapFinding(rule: .instanceCancellationInScope, line: 3, subject: "task")
        ])
    }

    @Test func boundNamesInsideAScope() throws {
        let source = """
        let worker = Task { }
        var detached = Task.detached { }
        let current: UnsafeCurrentTask? = nil
        var unsafe = withUnsafeCurrentTask { $0 }
        func f(handle: Task<Void, Never>) {}
        withTaskCancellationScope { scope in
            _ = worker.isCancelled
            _ = detached.isCancelled
            _ = current?.isCancelled
            _ = handle.isCancelled
            _ = unsafe?.isCancelled
        }
        """
        #expect(try scan(source) == [
            TrapFinding(rule: .taskHandleInScope, line: 7, subject: "worker"),
            TrapFinding(rule: .taskHandleInScope, line: 8, subject: "detached"),
            TrapFinding(rule: .instanceCancellationInScope, line: 9, subject: "current"),
            TrapFinding(rule: .taskHandleInScope, line: 10, subject: "handle"),
            TrapFinding(rule: .instanceCancellationInScope, line: 11, subject: "unsafe")
        ])
    }

    @Test func innerParametersShadowOuterOnes() throws {
        let source = """
        withTaskCancellationScope { scope in
            withUnsafeCurrentTask { scope in _ = scope?.isCancelled }
        }
        let t = Task { }
        withTaskCancellationScope { t in _ = t.isCancelled }
        """
        #expect(try scan(source) == [TrapFinding(rule: .instanceCancellationInScope, line: 2, subject: "scope")])
    }

    @Test func closureParametersShadowFileLevelTaskNames() throws {
        let source = """
        let u = withUnsafeCurrentTask { $0 }
        let h = Task { }
        withTaskCancellationScope { s in
            _ = items.map { u in u.isCancelled }
            _ = items.map { h in h.isCancelled }
        }
        """
        #expect(try scan(source) == [
            TrapFinding(rule: .unknownReceiverInScope, line: 4, subject: "u"),
            TrapFinding(rule: .unknownReceiverInScope, line: 5, subject: "h")
        ])
    }

    @Test func cancellingABoundUnsafeTaskIsAnError() throws {
        let source = """
        let t = withUnsafeCurrentTask { $0 }
        t?.cancel()
        func f(u: UnsafeCurrentTask) { u.cancel() }
        withTaskCancellationScope { t in t.cancel() }
        """
        #expect(try scan(source) == [
            TrapFinding(rule: .wholeTaskCancel, line: 2, subject: "t"),
            TrapFinding(rule: .wholeTaskCancel, line: 3, subject: "u")
        ])
    }

    @Test func signaturesAndNestedCaptureListsKeepTheScopeName() throws {
        let source = """
        withTaskCancellationScope { (scope: TaskCancellationScope) async throws -> Void in _ = scope.isCancelled }
        withTaskCancellationScope { [x = a[0]] scope in _ = scope.isCancelled }
        """
        #expect(try scan(source).isEmpty)
    }

    @Test func captureListsAndAttributesKeepTheScopeName() throws {
        let source = """
        withTaskCancellationScope { [weak self] scope in _ = scope.isCancelled }
        withTaskCancellationScope { @Sendable scope in _ = scope.isCancelled }
        withTaskCancellationScope { [a, b] (scope: TaskCancellationScope) in _ = scope.isCancelled }
        withUnsafeCurrentTask { [x] t in t?.cancel() }
        """
        #expect(try scan(source) == [TrapFinding(rule: .wholeTaskCancel, line: 4, subject: "t")])
    }

    @Test func extendedRegexLiteralsAreSkipped() throws {
        let source = """
        let r = #/a"b{/#
        let s = ##/x/#y/##
        withTaskCancellationScope { scope in _ = other.isCancelled }
        """
        #expect(try scan(source) == [TrapFinding(rule: .unknownReceiverInScope, line: 3, subject: "other")])
        // A single "/#" must not end a "##/" literal: the "{" after it is inside the regex.
        #expect(try scan("let s = ##/x/#{/##\nwithTaskCancellationScope { s in _ = o.isCancelled }")
                == [TrapFinding(rule: .unknownReceiverInScope, line: 2, subject: "o")])
        // A lone "/" inside a "##/" literal doesn't end it either.
        #expect(try scan("let s = ##/a/xy{/##").isEmpty)
        #expect(throws: ScanError.unterminatedRegex(line: 2)) { try scanner.scan(source: "x\n#/abc") }
    }

    @Test func unknownReceiversInsideAScopeAreReview() throws {
        let source = """
        withTaskCancellationScope { scope in
            _ = group.isCancelled
            _ = items.filter { $0.isCancelled }
            _ = make().isCancelled
        }
        """
        #expect(try scan(source) == [
            TrapFinding(rule: .unknownReceiverInScope, line: 2, subject: "group"),
            TrapFinding(rule: .unknownReceiverInScope, line: 3, subject: "$0"),
            TrapFinding(rule: .unknownReceiverInScope, line: 4, subject: "expression")
        ])
        #expect(try scan(source).allSatisfy { $0.severity == .review })
    }

    @Test func instanceReadsOutsideAnyScopeAreNotReported() throws {
        let source = """
        let worker = Task { }
        _ = worker.isCancelled
        withUnsafeCurrentTask { $0?.isCancelled }
        withTaskCancellationScope { scope in }
        _ = worker.isCancelled
        """
        #expect(try scan(source).isEmpty)
    }

    @Test func aScopeFunctionMentionedAsAValueOpensNoScope() throws {
        let source = """
        let f = withTaskCancellationScope
        run { _ = worker.isCancelled }
        """
        #expect(try scan(source).isEmpty)
    }

    @Test func punctuationAfterAScopeNameClearsIt() throws {
        #expect(try scan("let f = withTaskCancellationScope ?? { _ = worker.isCancelled }").isEmpty)
    }

    @Test func onlyTaskCreationsBindTaskNames() throws {
        let source = """
        let priority = Task.currentPriority
        withTaskCancellationScope { scope in _ = priority.isCancelled }
        """
        #expect(try scan(source) == [TrapFinding(rule: .unknownReceiverInScope, line: 2, subject: "priority")])
    }

    @Test func underscoreParameterScopeDoesNotNameTheScope() throws {
        let source = """
        withTaskCancellationScope { _ in
            withUnsafeCurrentTask { $0?.isCancelled }
            _ = _.isCancelled
        }
        """
        #expect(try scan(source).map(\.rule) == [.instanceCancellationInScope, .unknownReceiverInScope])
    }

    @Test func declaringIsCancelledIsNotARead() throws {
        #expect(try scan("withTaskCancellationScope { s in var isCancelled = false }").isEmpty)
    }

    // MARK: Whole-task cancel

    @Test func namedUnsafeTaskCancelIsAnErrorAnywhere() throws {
        let findings = try scan("withUnsafeCurrentTask { t in t?.cancel() }")
        #expect(findings == [TrapFinding(rule: .wholeTaskCancel, line: 1, subject: "t")])
    }

    @Test func cancellingOtherThingsIsFine() throws {
        let source = """
        let worker = Task { }
        worker.cancel()
        withTaskCancellationScope { scope in scope.cancel() }
        withUnsafeCurrentTask { $0?.cancel }
        """
        #expect(try scan(source).isEmpty)
    }

    // MARK: catch inside a scope

    @Test func catchingCancellationInsideAScopeIsReview() throws {
        let source = """
        withTaskCancellationScope { scope in
            do { } catch is CancellationError { }
            do { } catch let e as CancellationError where flag { }
            do { } catch { }
            do { } catch let e as URLError { }
            do { } catch let error { }
            do { } catch where flag { }
        }
        do { } catch is CancellationError { }
        do { } catch { }
        """
        #expect(try scan(source) == [
            TrapFinding(rule: .cancellationCaughtInsideScope, line: 2, subject: "CancellationError"),
            TrapFinding(rule: .cancellationCaughtInsideScope, line: 3, subject: "CancellationError"),
            TrapFinding(rule: .cancellationCaughtInsideScope, line: 4, subject: "catch-all"),
            TrapFinding(rule: .cancellationCaughtInsideScope, line: 6, subject: "catch-all"),
            TrapFinding(rule: .cancellationCaughtInsideScope, line: 7, subject: "catch-all")
        ])
    }

    // MARK: Lexing

    @Test func commentsAndStringsAreIgnored() throws {
        let source = #"""
        withTaskCancellationScope { scope in
            // worker.isCancelled
            /* outer /* nested */ withUnsafeCurrentTask { $0?.cancel() } */
            print("worker.isCancelled { ")
            print(#"raw \(worker.isCancelled) " } "#)
            print("""
            catch is CancellationError {
            """)
            print("a \(flag ? "}" : "{") b")
            print("\(g(1) + "{")")
            _ = worker.isCancelled
        }
        """#
        #expect(try scan(source) == [TrapFinding(rule: .unknownReceiverInScope, line: 11, subject: "worker")])
    }

    @Test func linesStayRightAfterCombiningMarks() throws {
        let source = "let s = \"e\u{301}\"\n\u{301}\nwithTaskCancellationScope { scope in\n _ = other.isCancelled }"
        #expect(try scan(source).map(\.line) == [4])
    }

    // MARK: Failing closed

    @Test func emptySourceThrows() {
        for source in ["", "  \n\t"] {
            #expect(throws: ScanError.emptySource) { try scanner.scan(source: source) }
        }
    }

    @Test func unbalancedInputThrows() {
        #expect(throws: ScanError.unbalancedBrace(line: 2)) { try scanner.scan(source: "{\n}}") }
        #expect(throws: ScanError.unbalancedBrace(line: 2)) { try scanner.scan(source: "{\n{ }") }
        #expect(throws: ScanError.unbalancedParenthesis(line: 1)) { try scanner.scan(source: "f())") }
        #expect(throws: ScanError.unbalancedParenthesis(line: 1)) { try scanner.scan(source: "f(\n") }
        #expect(throws: ScanError.unbalancedParenthesis(line: 3)) { try scanner.scan(source: "{\n(\n}") }
    }

    @Test func unterminatedLiteralsThrow() {
        #expect(throws: ScanError.unterminatedString(line: 2)) { try scanner.scan(source: "x\n\"abc\ny\"") }
        #expect(throws: ScanError.unterminatedString(line: 1)) { try scanner.scan(source: "\"\"\"\nabc") }
        #expect(throws: ScanError.unterminatedString(line: 1)) { try scanner.scan(source: "\"a \\(b") }
        #expect(throws: ScanError.unterminatedComment(line: 1)) { try scanner.scan(source: "/* a /* b */") }
    }

    @Test func severityOrdersReviewBelowError() {
        #expect(TrapSeverity.review < .error)
        #expect(!(TrapSeverity.error < .review))
        #expect(!(TrapSeverity.error < .error))
        #expect(!(TrapSeverity.review < .review))
        #expect(TrapRule.allCases.map(\.severity) == [.error, .review, .review, .error, .review])
        #expect(TrapRule.allCases.map(\.specRuleIDs) == [["R3"], ["R3"], ["R3"], ["R6"], ["R2"]])
    }
}
