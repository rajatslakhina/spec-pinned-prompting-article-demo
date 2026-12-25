import Testing
@testable import SpecPin

@Suite struct SpecCardTests {
    let valid = SpecRule(id: "R1", quote: "q", keyTerms: [["a"]])

    @Test func sampleCardHasSixRulesInOrder() {
        #expect(SpecCard.se0568.rules.map(\.id) == ["R1", "R2", "R3", "R4", "R5", "R6"])
        #expect(SpecCard.se0568.proposal == "SE-0568")
    }

    @Test func pinnedPromptIsExactlyTheOneTheRecordedRunsUsed() throws {
        let task = try Fixture.text("task-pinned.txt").trimmingCharacters(in: .newlines)
        let prompt = try PromptAssembler.pinnedPrompt(
            card: .se0568,
            sourceName: "the accepted Swift Evolution proposal SE-0568",
            task: task
        )
        #expect(prompt == (try Fixture.text("prompt-pinned.txt")))
    }

    @Test func promptForOneRuleCardNamesThatRule() throws {
        let card = try SpecCard(proposal: "P", title: "T", sourceURL: "u", rules: [valid])
        let prompt = try PromptAssembler.pinnedPrompt(card: card, sourceName: "S", task: "Do it.")
        #expect(prompt.contains("starting with its id (R1: ...)."))
        #expect(prompt.hasSuffix("Do it.\n"))
    }

    @Test func reviewEntryCarriesEveryRuleLineAndTheSource() {
        let entry = SpecCard.se0568.reviewEntry()
        #expect(entry.hasPrefix("## SE-0568: Task cancellation scopes\n"))
        #expect(entry.contains(SpecCard.se0568.sourceURL))
        for rule in SpecCard.se0568.rules {
            #expect(entry.contains("- \(rule.promptLine)\n"))
        }
    }

    @Test func paraphrasedRuleQuotesOnlyTheSourceWords() throws {
        let rule = try #require(SpecCard.se0568.rules.last)
        #expect(rule.promptLine.hasPrefix("R6: Cancelling the current task with `withUnsafeCurrentTask { $0?.cancel() }` \""))
        #expect(rule.promptLine.hasSuffix("can't be undone.\""))
    }

    @Test func rejectsAnEmptyCard() {
        #expect(throws: SpecCardError.noRules) {
            try SpecCard(proposal: "P", title: "T", sourceURL: "u", rules: [])
        }
    }

    @Test func rejectsEmptyAndRepeatedIDs() {
        #expect(throws: SpecCardError.emptyRuleID) {
            try SpecCard(proposal: "P", title: "T", sourceURL: "u",
                         rules: [SpecRule(id: "", quote: "q", keyTerms: [["a"]])])
        }
        #expect(throws: SpecCardError.duplicateRuleID("R1")) {
            try SpecCard(proposal: "P", title: "T", sourceURL: "u", rules: [valid, valid])
        }
    }

    @Test func rejectsEmptyQuotesAndKeyTerms() {
        #expect(throws: SpecCardError.emptyQuote("R1")) {
            try SpecCard(proposal: "P", title: "T", sourceURL: "u",
                         rules: [SpecRule(id: "R1", quote: " \n", keyTerms: [["a"]])])
        }
        for terms in [[[String]](), [[]], [["a"], [" "]]] {
            #expect(throws: SpecCardError.emptyKeyTerms("R1")) {
                try SpecCard(proposal: "P", title: "T", sourceURL: "u",
                             rules: [SpecRule(id: "R1", quote: "q", keyTerms: terms)])
            }
        }
    }

    @Test(arguments: ["  ", " R1", "R1 ", "A", "rule-1", "1R", "R1a", "R\u{0661}", "\u{0416}1"])
    func rejectsIDsTheRestatementCheckCantRead(id: String) {
        #expect(throws: SpecCardError.invalidRuleID(id)) {
            try SpecCard(proposal: "P", title: "T", sourceURL: "u",
                         rules: [SpecRule(id: id, quote: "q", keyTerms: [["a"]])])
        }
    }

    @Test func acceptsLettersThenDigits() throws {
        let card = try SpecCard(proposal: "P", title: "T", sourceURL: "u",
                                rules: [SpecRule(id: "SE12", quote: "q", keyTerms: [["a"]])])
        #expect(card.rules.map(\.id) == ["SE12"])
    }

    @Test func promptRejectsBlankSourceOrTask() {
        #expect(throws: PromptError.blankSourceName) {
            try PromptAssembler.pinnedPrompt(card: .se0568, sourceName: " \n", task: "Do it.")
        }
        #expect(throws: PromptError.blankTask) {
            try PromptAssembler.pinnedPrompt(card: .se0568, sourceName: "S", task: "\t")
        }
    }

    @Test func promptCanLeaveOutTheTrainingClaim() throws {
        let prompt = try PromptAssembler.pinnedPrompt(card: .se0568, sourceName: "S", task: "Do it.", claimNewerThanTraining: false)
        #expect(prompt.hasPrefix("Before you write code, read these rules. They are quoted from S:\n"))
        #expect(!prompt.contains("training"))
    }

    @Test func acceptsASingleValidRule() throws {
        let card = try SpecCard(proposal: "P", title: "T", sourceURL: "u", rules: [valid])
        #expect(card.rules == [valid])
    }
}
