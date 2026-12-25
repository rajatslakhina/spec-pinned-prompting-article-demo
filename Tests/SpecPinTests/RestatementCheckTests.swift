import Testing
@testable import SpecPin

@Suite struct RestatementCheckTests {
    let card = SpecCard.se0568

    @Test(arguments: Fixture.pinnedRuns)
    func everyRecordedPinnedRunRestatesAllSixRules(run: String) throws {
        let report = try RestatementCheck.check(reply: Fixture.run(run), against: card)
        #expect(report.passed)
        #expect(report.rules.map(\.status) == Array(repeating: .restated, count: 6))
        #expect(report.unexpectedIDs.isEmpty)
    }

    @Test(arguments: ["cold-1", "cold-2", "cold-3", "cold-5"])
    func coldRunsRestateNothing(run: String) throws {
        let report = try RestatementCheck.check(reply: Fixture.run(run), against: card)
        #expect(!report.passed)
        #expect(report.rules.allSatisfy { $0.status == .missing })
    }

    @Test func emptyOrBlankReplyFailsClosed() throws {
        #expect(try Fixture.run("cold-4").isEmpty)
        for reply in ["", " \n\t"] {
            #expect(throws: RestatementError.emptyReply) {
                try RestatementCheck.check(reply: reply, against: card)
            }
        }
    }

    func reply(replacing id: String, with line: String?) throws -> String {
        let lines = try Fixture.run("pinned-4").components(separatedBy: "\n")
        return lines.compactMap { $0.hasPrefix("\(id):") ? line : $0 }.joined(separator: "\n")
    }

    @Test func aRestatementThatDropsTheKeyIdeaIsFlagged() throws {
        // Hand-written: R3 restated without "only"/"ignore"/"don't".
        let text = try reply(replacing: "R3", with: "R3: Instance members on Task see the scope's cancellation.")
        let report = try RestatementCheck.check(reply: text, against: card)
        #expect(!report.passed)
        #expect(report.rules[2].status == .missingKeyTerms([1]))
        #expect(report.rules[2].text == "Instance members on Task see the scope's cancellation.")
    }

    @Test func aMissingRuleIsFlagged() throws {
        let report = try RestatementCheck.check(reply: reply(replacing: "R4", with: nil), against: card)
        #expect(report.rules[3] == RuleRestatement(ruleID: "R4", status: .missing, text: nil))
        #expect(!report.passed)
    }

    @Test func aRepeatedRuleIsFlagged() throws {
        let text = try Fixture.run("pinned-4").replacingOccurrences(of: "R5:", with: "R1:")
        let report = try RestatementCheck.check(reply: text, against: card)
        #expect(report.rules[0].status == .duplicate)
        #expect(report.rules[4].status == .missing)
    }

    @Test func anUnknownIDFailsTheReport() throws {
        let text = try reply(replacing: "R6", with: nil).replacingOccurrences(
            of: "```swift", with: "R7: Something the card never said.\nR6: Cancelling the current task through withUnsafeCurrentTask can't be undone.\n```swift")
        let report = try RestatementCheck.check(reply: text, against: card)
        #expect(report.rules[5].status == .restated)
        #expect(report.unexpectedIDs == ["R7"])
        #expect(!report.passed)
    }

    @Test func aRepeatedUnknownIDIsListedOnce() throws {
        let rule = SpecRule(id: "R1", quote: "q", keyTerms: [["a"]])
        let one = try SpecCard(proposal: "P", title: "T", sourceURL: "u", rules: [rule])
        let report = try RestatementCheck.check(reply: "R1: a\nR9: x\nR9: y\nR8: z", against: one)
        #expect(report.unexpectedIDs == ["R9", "R8"])
    }

    @Test func linesAfterTheFirstCodeFenceAreIgnored() throws {
        let text = "```swift\nR1: scope only\n```"
        let report = try RestatementCheck.check(reply: text, against: card)
        #expect(report.rules[0].status == .missing)
    }

    @Test func bulletAndBoldPrefixesAreAccepted() {
        #expect(RestatementCheck.splitID("- R1: a").map { "\($0.0)|\($0.1)" } == "R1|a")
        #expect(RestatementCheck.splitID("* R2: b").map { "\($0.0)|\($0.1)" } == "R2|b")
        #expect(RestatementCheck.splitID("**R3:** c").map { "\($0.0)|\($0.1)" } == "R3|c")
        #expect(RestatementCheck.splitID("  R10:d").map { "\($0.0)|\($0.1)" } == "R10|d")
        #expect(RestatementCheck.splitID("**R4**: e").map { "\($0.0)|\($0.1)" } == "R4|e")
        #expect(RestatementCheck.splitID("1. R5: f").map { "\($0.0)|\($0.1)" } == "R5|f")
        #expect(RestatementCheck.splitID("12. R6: g").map { "\($0.0)|\($0.1)" } == "R6|g")
        #expect(RestatementCheck.splitID("1.R5: h").map { "\($0.0)|\($0.1)" } == nil)
        #expect(RestatementCheck.splitID("1abR3: t").map { "\($0.0)|\($0.1)" } == nil)
    }

    @Test func linesThatAreNotIDsAreSkipped() {
        for line in ["Note: no digits", "3: no letters", "R3a: trailing letter", "R 3: space", "no colon R3", ": R3"] {
            #expect(RestatementCheck.splitID(line).map { "\($0.0)|\($0.1)" } == nil)
        }
    }

    @Test func keyTermsMatchWholeWordsOnly() {
        #expect(RestatementCheck.containsWord("up", in: "it never travels up."))
        #expect(RestatementCheck.containsWord("Task.isCancelled", in: "the static `Task.isCancelled` reads"))
        #expect(RestatementCheck.containsWord("even if", in: "Runs even if cancelled"))
        #expect(!RestatementCheck.containsWord("up", in: "supposedly"))
        #expect(!RestatementCheck.containsWord("only", in: "commonly"))
        #expect(RestatementCheck.containsWord("check", in: "it checks"))
        #expect(RestatementCheck.containsWord("check", in: "checking cancellation"))
        #expect(RestatementCheck.containsWord("ignore", in: "it ignored scopes"))
        #expect(RestatementCheck.containsWord("ignore", in: "it ignores"))
        #expect(RestatementCheck.containsWord("ignore", in: "ignore, then"))
        #expect(!RestatementCheck.containsWord("check", in: "recheck"))
        #expect(!RestatementCheck.containsWord("check", in: "checkpoint"))
        #expect(!RestatementCheck.containsWord("check", in: "checkings"))
        #expect(!RestatementCheck.containsWord("up", in: "upward"))
        #expect(RestatementCheck.containsWord("up", in: "up"))
        #expect(!RestatementCheck.containsWord("", in: "anything"))
        #expect(!RestatementCheck.containsWord("", in: " "))
        #expect(!RestatementCheck.containsWord("long term", in: "term"))
        #expect(!RestatementCheck.containsWord("up", in: "up2"))
    }

    @Test func aSubstringIsNotAKeyTerm() throws {
        let rule = SpecRule(id: "R5", quote: "q", keyTerms: [["never"], ["up"]])
        let one = try SpecCard(proposal: "P", title: "T", sourceURL: "u", rules: [rule])
        let report = try RestatementCheck.check(reply: "R5: it is never supposedly cancelled", against: one)
        #expect(report.rules[0].status == .missingKeyTerms([1]))
    }

    @Test func keyTermsMatchCaseInsensitively() throws {
        let rule = SpecRule(id: "R1", quote: "q", keyTerms: [["Never"]])
        let one = try SpecCard(proposal: "P", title: "T", sourceURL: "u", rules: [rule])
        #expect(try RestatementCheck.check(reply: "R1: it NEVER happens", against: one).passed)
        #expect(!(try RestatementCheck.check(reply: "R1: it always happens", against: one).passed))
    }
}
