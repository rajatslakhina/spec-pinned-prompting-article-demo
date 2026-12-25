import Foundation

/// One rule from a language proposal or changelog, quoted exactly.
public struct SpecRule: Sendable, Hashable, Identifiable {
    /// Short id the model must use when it restates the rule ("R3").
    public let id: String
    /// The source's own words, copied exactly (a whole sentence or a fragment
    /// of one). When `paraphrase` is set, it is your own lead-in and `quote` is
    /// the quoted fragment that follows it.
    public let quote: String
    /// Optional lead-in for rules whose quote is a fragment of a longer sentence.
    public let paraphrase: String?
    /// Groups of terms a faithful restatement must contain: every group must be
    /// matched by at least one of its terms (case-insensitive, at the start of
    /// a word, allowing the endings s, es, d, ed and ing).
    public let keyTerms: [[String]]

    public init(id: String, quote: String, paraphrase: String? = nil, keyTerms: [[String]]) {
        self.id = id
        self.quote = quote
        self.paraphrase = paraphrase
        self.keyTerms = keyTerms
    }

    /// The line the prompt shows for this rule.
    public var promptLine: String {
        if let paraphrase {
            return "\(id): \(paraphrase) \"\(quote)\""
        }
        return "\(id): \"\(quote)\""
    }
}

/// The rules of one new language feature, as the prompt will carry them.
public struct SpecCard: Sendable, Hashable {
    public let proposal: String
    public let title: String
    public let sourceURL: String
    public let rules: [SpecRule]

    /// Fails if `rules` is empty, an id is empty, not letters followed by
    /// digits ("R1"), or repeated, a quote is empty, or a rule has a key-term
    /// group with no terms. Ids must have the shape `RestatementCheck` reads.
    public init(proposal: String, title: String, sourceURL: String, rules: [SpecRule]) throws(SpecCardError) {
        guard !rules.isEmpty else { throw .noRules }
        var seen = Set<String>()
        for rule in rules {
            let id = rule.id
            guard !id.isEmpty else { throw .emptyRuleID }
            guard Self.isValidID(id) else { throw .invalidRuleID(id) }
            guard seen.insert(id).inserted else { throw .duplicateRuleID(id) }
            guard !rule.quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw .emptyQuote(id)
            }
            guard !rule.keyTerms.isEmpty, rule.keyTerms.allSatisfy({ group in
                !group.isEmpty && group.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            }) else { throw .emptyKeyTerms(id) }
        }
        self.proposal = proposal
        self.title = title
        self.sourceURL = sourceURL
        self.rules = rules
    }

    /// Letters then digits, ASCII only: "R1", "SE12".
    static func isValidID(_ id: String) -> Bool {
        let letters = id.prefix { $0.isASCII && $0.isLetter }
        let digits = id.dropFirst(letters.count)
        return !letters.isEmpty && !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// A ready-to-paste REVIEW.md (or skill) entry, so the same rules reach
    /// every engineer's agent after this one conversation ends.
    public func reviewEntry() -> String {
        var lines = ["## \(proposal): \(title)", "", "Source: \(sourceURL)", ""]
        for rule in rules {
            lines.append("- \(rule.promptLine)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public enum SpecCardError: Error, Equatable, Sendable {
    case noRules
    case emptyRuleID
    case invalidRuleID(String)
    case duplicateRuleID(String)
    case emptyQuote(String)
    case emptyKeyTerms(String)
}

