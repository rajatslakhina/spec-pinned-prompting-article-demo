/// A small Swift tokenizer: enough to find braces, identifiers and member
/// access while skipping comments and string literals. It works on Unicode
/// scalars so line numbers stay right next to combining marks.
struct Token: Equatable {
    enum Kind: Equatable {
        case identifier(String)
        case punctuation(Unicode.Scalar)
    }
    let kind: Kind
    let line: Int

    var identifier: String? {
        if case .identifier(let name) = kind { return name }
        return nil
    }

    func isPunct(_ scalar: Unicode.Scalar) -> Bool {
        kind == .punctuation(scalar)
    }
}

public enum ScanError: Error, Equatable, Sendable {
    case emptySource
    case unterminatedString(line: Int)
    case unterminatedComment(line: Int)
    case unterminatedRegex(line: Int)
    case unbalancedBrace(line: Int)
    case unbalancedParenthesis(line: Int)
}

struct SwiftLexer {
    private let scalars: [Unicode.Scalar]
    private var index = 0
    private var line = 1

    init(_ source: String) {
        scalars = Array(source.unicodeScalars)
    }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        let target = index + offset
        return target < scalars.count ? scalars[target] : nil
    }

    private mutating func advance() {
        if scalars[index] == "\n" { line += 1 }
        index += 1
    }

    static func isIdentifierStart(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "_" || scalar == "$" || scalar.properties.isXIDStart
    }

    static func isIdentifierContinue(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "$" || scalar.properties.isXIDContinue
    }

    mutating func tokenize() throws(ScanError) -> [Token] {
        var tokens: [Token] = []
        while let scalar = peek() {
            if scalar == "/" && peek(1) == "/" {
                while let next = peek(), next != "\n" { advance() }
            } else if scalar == "/" && peek(1) == "*" {
                try skipBlockComment()
            } else if scalar == "\"" || (scalar == "#" && startsRawString()) {
                try skipString()
            } else if scalar == "#" && startsExtendedRegex() {
                try skipExtendedRegex()
            } else if Self.isIdentifierStart(scalar) {
                let startLine = line
                var name = String.UnicodeScalarView()
                while let next = peek(), Self.isIdentifierContinue(next) {
                    name.append(next)
                    advance()
                }
                tokens.append(Token(kind: .identifier(String(name)), line: startLine))
            } else if scalar.properties.isWhitespace {
                advance()
            } else {
                tokens.append(Token(kind: .punctuation(scalar), line: line))
                advance()
            }
        }
        return tokens
    }

    private func startsRawString() -> Bool {
        var offset = 0
        while peek(offset) == "#" { offset += 1 }
        return peek(offset) == "\""
    }

    /// `#/.../#`, `##/.../##`: extended regex literals.
    private func startsExtendedRegex() -> Bool {
        var offset = 0
        while peek(offset) == "#" { offset += 1 }
        return peek(offset) == "/"
    }

    private mutating func skipExtendedRegex() throws(ScanError) {
        let startLine = line
        var hashes = 0
        while peek() == "#" { hashes += 1; advance() }
        advance() // the opening "/"
        while true {
            guard peek() != nil else { throw .unterminatedRegex(line: startLine) }
            if peek() == "/" && escapeHashesMatch(hashes, from: 1) {
                for _ in 0...hashes { advance() }
                return
            }
            advance()
        }
    }

    private mutating func skipBlockComment() throws(ScanError) {
        let startLine = line
        var depth = 0
        repeat {
            guard let scalar = peek() else { throw .unterminatedComment(line: startLine) }
            if scalar == "/" && peek(1) == "*" {
                depth += 1
                advance(); advance()
            } else if scalar == "*" && peek(1) == "/" {
                depth -= 1
                advance(); advance()
            } else {
                advance()
            }
        } while depth > 0
    }

    /// Skips a string literal starting at the current position: plain,
    /// multi-line (`"""`) and raw (`#"..."#`), including interpolations.
    private mutating func skipString() throws(ScanError) {
        let startLine = line
        var hashes = 0
        while peek() == "#" { hashes += 1; advance() }
        let multiline = peek() == "\"" && peek(1) == "\"" && peek(2) == "\""
        let quoteCount = multiline ? 3 : 1
        for _ in 0..<quoteCount { advance() }
        while true {
            guard let scalar = peek() else { throw .unterminatedString(line: startLine) }
            if scalar == "\n" && !multiline { throw .unterminatedString(line: startLine) }
            if scalar == "\\" && escapeHashesMatch(hashes, from: 1) {
                let afterHashes = 1 + hashes
                if peek(afterHashes) == "(" {
                    for _ in 0...afterHashes { advance() }
                    try skipInterpolation(startLine: startLine)
                } else {
                    for _ in 0...afterHashes where peek() != nil { advance() }
                }
                continue
            }
            if scalar == "\"" && closesString(quoteCount: quoteCount, hashes: hashes) {
                for _ in 0..<(quoteCount + hashes) { advance() }
                return
            }
            advance()
        }
    }

    private func escapeHashesMatch(_ hashes: Int, from offset: Int) -> Bool {
        (0..<hashes).allSatisfy { peek(offset + $0) == "#" }
    }

    private func closesString(quoteCount: Int, hashes: Int) -> Bool {
        for i in 0..<quoteCount where peek(i) != "\"" { return false }
        for i in 0..<hashes where peek(quoteCount + i) != "#" { return false }
        return true
    }

    /// Called just after `\(`; skips to the matching `)`, skipping nested strings.
    private mutating func skipInterpolation(startLine: Int) throws(ScanError) {
        var depth = 1
        while depth > 0 {
            guard let scalar = peek() else { throw .unterminatedString(line: startLine) }
            if scalar == "\"" || (scalar == "#" && startsRawString()) {
                try skipString()
                continue
            }
            if scalar == "(" { depth += 1 }
            if scalar == ")" { depth -= 1 }
            advance()
        }
    }
}
