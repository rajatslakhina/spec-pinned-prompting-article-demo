import SpecPin
import SwiftUI

/// One recorded Claude reply, checked live by the library on launch.
struct RunRow: Identifiable {
    let id: String
    let hasCode: Bool
    /// False when the bundled reply couldn't be read (shown as an error).
    let loaded: Bool
    let restated: Int
    let findings: [TrapFinding]
    let scanError: String?
    /// Scenario S4 from Experiment/scenarios.log (caller cancelled first, API never checks).
    let s4: ScenarioLog.Outcome?

    static func load() -> [RunRow] {
        let s4 = ScenarioLog.s4Outcomes()
        let names = (1...5).map { "pinned-\($0)" } + (1...5).map { "cold-\($0)" }
        return names.map { name in
            let loadedReply = Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "runs")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            let reply = loadedReply ?? ""
            let restated = (try? RestatementCheck.check(reply: reply, against: .se0568))
                .map { $0.rules.filter { $0.status == .restated }.count } ?? 0
            let code = Self.code(in: reply)
            var findings: [TrapFinding] = []
            var scanError: String?
            if let code {
                do { findings = try TrapScanner().scan(source: code) } catch { scanError = "\(error)" }
            }
            return RunRow(id: name, hasCode: code != nil, loaded: loadedReply != nil, restated: restated,
                          findings: findings, scanError: scanError, s4: s4[name])
        }
    }

    static func code(in reply: String) -> String? {
        guard let start = reply.range(of: "```swift\n"),
              let end = reply.range(of: "```", range: start.upperBound..<reply.endIndex) else { return nil }
        return String(reply[start.upperBound..<end.lowerBound])
    }
}

enum ScenarioLog {
    struct Outcome {
        /// "returned", "threw CancellationError", ...
        let result: String
        /// Event names handled, from "handled=a,b".
        let handled: [String]
        /// The outcome the scenario expects: the cancelled caller gets CancellationError.
        var isExpected: Bool { result == "threw CancellationError" }
        var summary: String {
            if result == "returned" {
                return handled.isEmpty ? "returned success, handled nothing" : "returned success, handled \(handled.joined(separator: ", "))"
            }
            return handled.isEmpty ? result : "\(result), handled \(handled.joined(separator: ", "))"
        }
    }

    /// Run name -> S4 outcome.
    static func s4Outcomes() -> [String: Outcome] {
        guard let url = Bundle.main.url(forResource: "scenarios", withExtension: "log"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var result: [String: Outcome] = [:]
        var current: String?
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("### ") {
                current = String(line.dropFirst(4)).components(separatedBy: ":").first
            } else if line.hasPrefix("S4"), let current {
                let parts = line.components(separatedBy: " | ")
                if parts.count > 2 {
                    let handled = parts[2].replacingOccurrences(of: "handled=", with: "")
                    result[current] = Outcome(result: parts[1],
                                              handled: handled.split(separator: ",").map(String.init))
                }
            }
        }
        return result
    }
}

struct RunsView: View {
    let rows = RunRow.load()

    var body: some View {
        List {
            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(row.id).font(.headline.monospaced())
                            Spacer()
                            Text(!row.loaded ? "missing reply" : row.hasCode ? "has code" : "no code")
                                .font(.caption).foregroundStyle(row.hasCode ? Color.secondary : Color.red)
                        }
                        if row.id.hasPrefix("pinned") {
                            Text("Restated \(row.restated) of \(SpecCard.se0568.rules.count) rules").font(.subheadline)
                        }
                        if row.hasCode {
                            Text(findingsText(row)).font(.subheadline)
                                .foregroundStyle(row.findings.contains { $0.severity == .error } ? .red : .primary)
                            if let s4 = row.s4 {
                                Label("S4: \(s4.summary)",
                                      systemImage: s4.isExpected ? "checkmark.circle" : "xmark.octagon")
                                    .font(.subheadline)
                                    .foregroundStyle(s4.isExpected ? .green : .red)
                            } else {
                                Label("S4: no entry in Experiment/scenarios.log", systemImage: "exclamationmark.triangle")
                                    .font(.subheadline)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("10 claude-sonnet-5-6 replies, pinned first. Checks run live; S4 is read from Experiment/scenarios.log.")
                    .textCase(nil)
            } footer: {
                Text("S4: the caller is cancelled before the call and the API never checks cancellation.")
            }
        }
    }

    func findingsText(_ row: RunRow) -> String {
        if let error = row.scanError { return "Scan failed: \(error)" }
        let errors = row.findings.filter { $0.severity == .error }.count
        let reviews = row.findings.count - errors
        return "Trap scan: \(errors) error\(errors == 1 ? "" : "s"), \(reviews) review note\(reviews == 1 ? "" : "s")"
    }
}

/// The card keeps the proposal's markdown backticks; the screen shows plain text.
func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "`", with: "")
}

struct RulesView: View {
    var body: some View {
        List {
            Section {
                ForEach(SpecCard.se0568.rules) { rule in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rule.id).font(.headline.monospaced())
                        Text(plain(rule.paraphrase.map { "\($0) \u{201C}\(rule.quote)\u{201D}" } ?? "\u{201C}\(rule.quote)\u{201D}"))
                            .font(.subheadline)
                    }
                }
            } header: {
                Text("Quoted from the accepted SE-0568 proposal").textCase(nil)
            }
        }
    }
}

struct TrapView: View {
    struct Sample: Identifiable {
        let id: String
        let label: String
        let code: String
    }

    let samples = [
        Sample(id: "trap", label: "Hand-written sample: the trap from the review thread", code: """
        let current = withUnsafeCurrentTask { $0 }
        try await withTaskCancellationScope { scope in
          try await client.subscribe(to: events) { e in
            if e.isCompletion { scope.cancel() }
            guard current?.isCancelled != true
            else { return }
            handle(e)
          }
        }
        """),
        Sample(id: "fixed", label: "The same loop with the static check", code: """
        try await withTaskCancellationScope { scope in
          try await client.subscribe(to: events) { e in
            if e.isCompletion { scope.cancel() }
            guard !Task.isCancelled else { return }
            handle(e)
          }
        }
        """)
    ]

    var body: some View {
        List(samples) { sample in
            Section {
                Text(sample.code).font(.system(size: 11, design: .monospaced))
                ForEach(Array(result(sample.code).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.subheadline)
                        .foregroundStyle(line.hasPrefix("error") ? .red : line.hasPrefix("review") ? .orange : .green)
                }
            } header: {
                Text(sample.label).textCase(nil)
            }
        }
    }

    func result(_ code: String) -> [String] {
        do {
            let findings = try TrapScanner().scan(source: code)
            if findings.isEmpty { return ["No findings"] }
            return findings.map { "\($0.severity.rawValue) line \($0.line): \($0.rule.rawValue) (\($0.rule.specRuleIDs.joined(separator: ", ")))" }
        } catch {
            return ["error: scan failed: \(error)"]
        }
    }
}
