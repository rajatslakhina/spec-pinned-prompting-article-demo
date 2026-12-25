#!/usr/bin/env python3
"""Mutation check: clones HEAD into a temp dir, applies one mutant at a time,
builds the tests, runs them, and reports KILLED / SURVIVED / BUILD-FAIL.

Usage: python3 -u Scripts/mutation-test.py
Exits 1 if any pattern doesn't match exactly once, or any mutant survives
or fails to build.
"""
import os, subprocess, sys, tempfile, time

S = "Sources/SpecPin/"
MUTANTS = [
    (S + "TrapScanner.swift", "guard parenDepth > 0 else", "guard parenDepth >= 0 else"),
    (S + "TrapScanner.swift", "guard frame.parenDepth == parenDepth else {", "guard frame.parenDepth == parenDepth || true else {"),
    (S + "TrapScanner.swift", "if let line = parenLines.first {", "if let line = parenLines.first, false {"),
    (S + "TrapScanner.swift", "if !stack.isEmpty {", "if false {"),
    (S + "TrapScanner.swift", "guard insideScope, let receiver = receiver(ofMemberAt: i)", "guard let receiver = receiver(ofMemberAt: i)"),
    (S + "TrapScanner.swift", 'if name == "Task", token(i - 2)?.identifier == "Task" { return }', 'if false, name == "Task" { return }'),
    (S + "TrapScanner.swift", "if isScopeName(name) { return }", "if false { return }"),
    (S + "TrapScanner.swift", 'if name != "_", first == nil { first = name }', 'if first == nil { first = name }'),
    (S + "TrapScanner.swift", 'guard token(i + 1)?.isPunct("(") == true,\n              let receiver', "guard let receiver"),
    (S + "TrapScanner.swift", 'keyword == "let" || keyword == "var" else { return }', 'keyword == "let" else { return }'),
    (S + "TrapScanner.swift", "let line = tokens[i].line\n        if pending != nil, parenDepth == pendingParenDepth {", "let line = tokens[i].line\n        if false {"),
    (S + "TrapScanner.swift", "default:\n                if pending != nil, parenDepth == pendingParenDepth {", "default:\n                if false {"),
    (S + "TrapScanner.swift", 'if let t = token(j), t.isPunct("?") || t.isPunct("!") { j -= 1 }', 'if let t = token(j), t.isPunct("?") { j -= 1 }'),
    (S + "TrapScanner.swift", "if isBindingValue(at: i), isTaskCreation(at: i) { recordBinding(before: i, into: &taskHandleNames) }", "if isBindingValue(at: i) { recordBinding(before: i, into: &taskHandleNames) }"),
    (S + "TrapScanner.swift", "case .taskHandleInScope, .unknownReceiverInScope, .cancellationCaughtInsideScope: .review", "case .taskHandleInScope, .unknownReceiverInScope, .cancellationCaughtInsideScope: .error"),
    (S + "TrapScanner.swift", "lhs == .review && rhs == .error", "lhs == .review"),
    (S + "TrapScanner.swift", "guard !source.unicodeScalars.allSatisfy({ $0.properties.isWhitespace }) else {", "guard !source.isEmpty else {"),
    (S + "SwiftLexer.swift", 'if scalar == "\\n" && !multiline { throw', 'if false && !multiline { throw'),
    (S + "SwiftLexer.swift", "depth += 1\n                advance(); advance()", "depth += 0\n                advance(); advance()"),
    (S + "SwiftLexer.swift", 'if peek(afterHashes) == "(" {', 'if false {'),
    (S + "SwiftLexer.swift", 'if scalar == "(" { depth += 1 }', 'if false { depth += 1 }'),
    (S + "RestatementCheck.swift", "unexpectedIDs.isEmpty && rules.allSatisfy", "rules.allSatisfy"),
    (S + "RestatementCheck.swift", "!rule.keyTerms[index].contains { containsWord($0, in: text) }", "!rule.keyTerms[index].contains { text.contains($0) }"),
    (S + "RestatementCheck.swift", 'let prose = reply.components(separatedBy: "```").first ?? ""', "let prose = reply"),
    (S + "RestatementCheck.swift", "guard SpecCard.isValidID(String(id)) else { return nil }", ""),
    (S + "RestatementCheck.swift", "default:\n                return RuleRestatement(ruleID: rule.id, status: .duplicate, text: nil)", "default:\n                return RuleRestatement(ruleID: rule.id, status: .restated, text: nil)"),
    (S + "SpecCard.swift", "guard seen.insert(id).inserted else", "guard seen.insert(id).inserted || true else"),
    (S + "SpecCard.swift", "!group.isEmpty && group.allSatisfy", "group.allSatisfy"),
    (S + "SpecCard.swift", "guard !rule.keyTerms.isEmpty, rule.keyTerms.allSatisfy", "guard rule.keyTerms.allSatisfy"),
    (S + "PromptAssembler.swift", "ids.count > 1", "ids.count > 0"),
    (S + "TrapScanner.swift", "if token(i - 1)?.isPunct(\".\") == true, isSpecialisedTaskType(endingAt: i - 2) { return }", ""),
    (S + "TrapScanner.swift", "if depth == 0 { return token(j - 1)?.identifier == \"Task\" }", "if depth == 0 { return true }"),
    (S + "TrapScanner.swift", "if t.isPunct(\"<\") { depth -= 1 }", ""),
    (S + "TrapScanner.swift", "return stack.last { $0.parameter == name }?.kind", "return stack.first { $0.parameter == name }?.kind"),
    (S + "TrapScanner.swift", "if name == \"$0\" {\n            return stack.last?.kind", "if name == \"$0\" {\n            return stack.first?.kind"),
    (S + "TrapScanner.swift", "if isUnsafeTaskParameter(name) || (!boundByClosure && unsafeTaskNames.contains(name)) {", "if isUnsafeTaskParameter(name) {"),
    (S + "TrapScanner.swift", "if isUnsafeTaskParameter(name) || (!boundByClosure && unsafeTaskNames.contains(name)) {", "if isUnsafeTaskParameter(name) || unsafeTaskNames.contains(name) {"),
    (S + "TrapScanner.swift", "} else if !boundByClosure && taskHandleNames.contains(name) {", "} else if false {"),
    (S + "TrapScanner.swift", "} else if !boundByClosure && taskHandleNames.contains(name) {", "} else if taskHandleNames.contains(name) {"),
    (S + "TrapScanner.swift", "if isUnsafeTaskParameter(name) || (bindingKind(of: name) == nil && unsafeTaskNames.contains(name)) {", "if isUnsafeTaskParameter(name) {"),
    (S + "TrapScanner.swift", "if isUnsafeTaskParameter(name) || (bindingKind(of: name) == nil && unsafeTaskNames.contains(name)) {", "if isUnsafeTaskParameter(name) || unsafeTaskNames.contains(name) {"),
    (S + "TrapScanner.swift", "guard insideScope else { return }\n        var j = i + 1\n        var typed", "var j = i + 1\n        var typed"),
    (S + "TrapScanner.swift", 'if t.identifier == "is" || t.identifier == "as" { typed = true }', 'if t.identifier == "is" { typed = true }'),
    (S + "TrapScanner.swift", "        if !typed {\n", "        if false {\n"),
    (S + "TrapScanner.swift", 'if t.isPunct("[") { depth += 1 }', ""),
    (S + "TrapScanner.swift", '|| t.isPunct(".") || t.isPunct("-")) {', '|| t.isPunct(".")) {'),
    (S + "SwiftLexer.swift", 'if peek() == "/" && escapeHashesMatch(hashes, from: 1) {', 'if peek() == "/" {'),
    (S + "RestatementCheck.swift", "} else if !unexpected.contains(id) {", "} else {"),
    (S + "RestatementCheck.swift", "guard before.map(isWordScalar) != true else { continue }", ""),
    (S + "RestatementCheck.swift", "if wordEnds(at: end) { return true }", "return true"),
    (S + "RestatementCheck.swift", "&& wordEnds(at: end + ending.count) {", "{"),
    (S + "RestatementCheck.swift", 'static let allowedEndings: [[Unicode.Scalar]] = ["s", "es", "d", "ed", "ing"]', 'static let allowedEndings: [[Unicode.Scalar]] = ["s", "es", "d", "ed"]'),
    (S + "RestatementCheck.swift", 'if !number.isEmpty, line.dropFirst(number.count).hasPrefix(". ") {', "if false {"),
    (S + "RestatementCheck.swift", 'if !number.isEmpty, line.dropFirst(number.count).hasPrefix(". ") {', 'if !number.isEmpty {'),
    (S + "PromptAssembler.swift", "guard !sourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .blankSourceName }", ""),
    (S + "PromptAssembler.swift", "guard !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .blankTask }", ""),
    (S + "SpecCard.swift", "guard !rules.isEmpty else { throw .noRules }", "guard true else { throw .noRules }"),
    (S + "SpecCard.swift", "guard !id.isEmpty else { throw .emptyRuleID }", "guard true else { throw .emptyRuleID }"),
    (S + "SpecCard.swift", "guard Self.isValidID(id) else", "guard true else"),
    (S + "SpecCard.swift", "return !letters.isEmpty && !digits.isEmpty &&", "return !letters.isEmpty &&"),
    (S + "SpecCard.swift", "digits.allSatisfy { $0.isASCII && $0.isNumber }", "digits.allSatisfy { $0.isNumber }"),
    (S + "SpecCard.swift", "let letters = id.prefix { $0.isASCII && $0.isLetter }", "let letters = id.prefix { $0.isLetter }"),
    (S + "SpecCard.swift", "guard !rule.quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {", "guard true else {"),
    (S + "RestatementCheck.swift", "guard !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {", "guard true else {"),
    (S + "RestatementCheck.swift", "case 0:", "case -1:"),
    (S + "RestatementCheck.swift", 'if text.hasPrefix("**") { text = text.dropFirst(2) }', ""),
    (S + "RestatementCheck.swift", 'if id.hasSuffix("**") { id = id.dropLast(2) }', ""),
    (S + "RestatementCheck.swift", "guard !needle.isEmpty, needle.count <= haystack.count else", "guard needle.count <= haystack.count else"),
    (S + "TrapScanner.swift", 'if token(j)?.isPunct("[") == true {', "if false {"),
    (S + "TrapScanner.swift", 'while token(j)?.isPunct("@") == true, token(j + 1)?.identifier != nil { j += 2 }', ""),
    (S + "TrapScanner.swift", "let limit = min(tokens.count, j + 12)", "let limit = min(tokens.count, j + 2)"),
    (S + "TrapScanner.swift", "i >= 0 && i < tokens.count ? tokens[i] : nil", "i < tokens.count ? tokens[i] : nil"),
    (S + "TrapScanner.swift", "                unsafeTaskNames.insert(bound)\n            }\n        case \"isCancelled\"", "                taskHandleNames.insert(bound)\n            }\n        case \"isCancelled\""),
    (S + "SwiftLexer.swift", '} else if scalar == "#" && startsExtendedRegex() {', "} else if false {"),
    (S + "PromptAssembler.swift", "let source = claimNewerThanTraining", "let source = true"),
]


def run(cmd, cwd, timeout):
    try:
        return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout).returncode
    except subprocess.TimeoutExpired:
        return "timeout"


def main():
    root = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
    commit = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=root, text=True).strip()
    work = tempfile.mkdtemp(prefix="specpin-mutation-")
    subprocess.check_call(["git", "clone", "-q", root, work])
    print(f"commit: {commit}\nclone: {work}\nmutants: {len(MUTANTS)}")
    bad = 0
    for path, old, _ in MUTANTS:
        count = open(os.path.join(work, path)).read().count(old)
        if count != 1:
            print(f"BAD PATTERN ({count} matches) in {path}: {old!r}")
            bad += 1
    if bad:
        sys.exit(1)
    if run(["swift", "build", "--build-tests"], work, 900) != 0 or run(["swift", "test", "--skip-build"], work, 900) != 0:
        print("baseline: tests fail on the unmutated clone")
        sys.exit(1)
    print("baseline: tests pass")
    killed = survived = build_fail = 0
    start = time.time()
    for n, (path, old, new) in enumerate(MUTANTS, 1):
        file = os.path.join(work, path)
        original = open(file).read()
        open(file, "w").write(original.replace(old, new))
        try:
            built = run(["swift", "build", "--build-tests"], work, 900)
            if built != 0:
                verdict = "BUILD-FAIL" + (" (timeout)" if built == "timeout" else "")
                build_fail += 1
            else:
                tested = run(["swift", "test", "--skip-build"], work, 300)
                if tested == 0:
                    verdict = "SURVIVED"
                    survived += 1
                elif tested == "timeout":
                    verdict = "SURVIVED (timeout, not a kill)"
                    survived += 1
                else:
                    verdict = "KILLED"
                    killed += 1
        finally:
            open(file, "w").write(original)
        print(f"{n:2d} {verdict:10s} {path.split('/')[-1]}: {old.splitlines()[0][:70]}")
    print(f"{killed} of {len(MUTANTS)} killed, {survived} survived, {build_fail} build failures, {time.time() - start:.0f}s")
    sys.exit(0 if killed == len(MUTANTS) else 1)


if __name__ == "__main__":
    main()
