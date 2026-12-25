import Foundation

/// How one rule fared in the model's restatement.
public enum RestatementStatus: Sendable, Equatable {
    case restated
    case missing
    /// Restated, but without any term from these key-term groups (by index).
    case missingKeyTerms([Int])
    /// The id was restated more than once.
    case duplicate
}

public struct RuleRestatement: Sendable, Equatable {
    public let ruleID: String
    public let status: RestatementStatus
    /// The restated line, without its id, if there was exactly one.
    public let text: String?

    public init(ruleID: String, status: RestatementStatus, text: String?) {
        self.ruleID = ruleID
        self.status = status
        self.text = text
    }
}

public struct RestatementReport: Sendable, Equatable {
    public let rules: [RuleRestatement]
    /// Ids that look like rule ids ("R7:") but are not on the card.
    public let unexpectedIDs: [String]

    public init(rules: [RuleRestatement], unexpectedIDs: [String]) {
        self.rules = rules
        self.unexpectedIDs = unexpectedIDs
    }

    /// True only when every rule was restated once with its key terms and no
    /// unknown id appeared.
    public var passed: Bool {
        unexpectedIDs.isEmpty && rules.allSatisfy { $0.status == .restated }
    }
}

public enum RestatementError: Error, Equatable, Sendable {
    case emptyReply
}

/// Checks that a reply restates every rule by id before its first code fence.
///
/// This is a gate on omissions, not on meaning: it catches a skipped rule or a
/// restatement with no listed term from one of the rule's key-term groups
/// (matched case-insensitively at the start of a word, with the endings s, es,
/// d, ed or ing allowed). It cannot tell a subtly wrong paraphrase from a right
/// one ("never needs to check" still contains "check"), and a synonym that
/// isn't listed counts as missing. A person still reads it.
public enum RestatementCheck {
    public static func check(reply: String, against card: SpecCard) throws(RestatementError) -> RestatementReport {
        guard !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw .emptyReply
        }
        let prose = reply.components(separatedBy: "```").first ?? ""
        var found: [String: [String]] = [:]
        var unexpected: [String] = []
        let cardIDs = Set(card.rules.map(\.id))
        for rawLine in prose.components(separatedBy: .newlines) {
            guard let (id, text) = splitID(rawLine) else { continue }
            if cardIDs.contains(id) {
                found[id, default: []].append(text)
            } else if !unexpected.contains(id) {
                unexpected.append(id)
            }
        }
        let results = card.rules.map { rule -> RuleRestatement in
            let texts = found[rule.id] ?? []
            switch texts.count {
            case 0:
                return RuleRestatement(ruleID: rule.id, status: .missing, text: nil)
            case 1:
                let text = texts[0]
                let missingGroups = rule.keyTerms.indices.filter { index in
                    !rule.keyTerms[index].contains { containsWord($0, in: text) }
                }
                let status: RestatementStatus = missingGroups.isEmpty ? .restated : .missingKeyTerms(missingGroups)
                return RuleRestatement(ruleID: rule.id, status: status, text: text)
            default:
                return RuleRestatement(ruleID: rule.id, status: .duplicate, text: nil)
            }
        }
        return RestatementReport(rules: results, unexpectedIDs: unexpected)
    }

    /// Endings a key term may carry: "check" matches "checks", "checking".
    static let allowedEndings: [[Unicode.Scalar]] = ["s", "es", "d", "ed", "ing"].map { Array($0.unicodeScalars) }

    /// True when `term` starts a word in `text` (no letter or digit directly
    /// before it) and ends it, optionally followed by one of `allowedEndings`,
    /// ignoring case: "up" matches "travels up" but not "supposedly" or
    /// "upward"; "check" matches "checking" but not "recheck" or "checkpoint".
    static func containsWord(_ term: String, in text: String) -> Bool {
        let haystack = Array(text.lowercased().unicodeScalars)
        let needle = Array(term.lowercased().unicodeScalars)
        guard !needle.isEmpty, needle.count <= haystack.count else { return false }
        func isWordScalar(_ s: Unicode.Scalar) -> Bool { s.properties.isAlphabetic || s.properties.numericType != nil }
        for start in 0...(haystack.count - needle.count)
        where Array(haystack[start..<(start + needle.count)]) == needle {
            let before = start > 0 ? haystack[start - 1] : nil
            guard before.map(isWordScalar) != true else { continue }
            let end = start + needle.count
            func wordEnds(at index: Int) -> Bool { index >= haystack.count || !isWordScalar(haystack[index]) }
            if wordEnds(at: end) { return true }
            for ending in allowedEndings
            where end + ending.count <= haystack.count
                && Array(haystack[end..<(end + ending.count)]) == ending
                && wordEnds(at: end + ending.count) {
                return true
            }
        }
        return false
    }

    /// "R3: text", "- R3: text", "1. R3: text", "**R3:** text", "**R3**: text"
    /// -> ("R3", "text"). An id is letters followed by digits, directly
    /// followed by a colon.
    static func splitID(_ rawLine: String) -> (String, String)? {
        var line = Substring(rawLine.trimmingCharacters(in: .whitespaces))
        let number = line.prefix { $0.isASCII && $0.isNumber }
        if !number.isEmpty, line.dropFirst(number.count).hasPrefix(". ") {
            line = line.dropFirst(number.count + 2)
        }
        for prefix in ["- ", "* ", "**"] where line.hasPrefix(prefix) {
            line = line.dropFirst(prefix.count)
        }
        guard let colon = line.firstIndex(of: ":") else { return nil }
        var id = line[..<colon]
        if id.hasSuffix("**") { id = id.dropLast(2) }
        guard SpecCard.isValidID(String(id)) else { return nil }
        var text = line[line.index(after: colon)...]
        if text.hasPrefix("**") { text = text.dropFirst(2) }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return (String(id), trimmed)
    }
}
