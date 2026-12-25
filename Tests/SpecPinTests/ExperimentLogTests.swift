import Foundation
import Testing

/// Pins the S1-S4 outcomes (both batches), the recorded batch's typecheck
/// results, the model, turns and costs against the logs and run JSON.
@Suite struct ExperimentLogTests {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func text(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    /// run name -> scenario prefix ("S4") -> outcome ("returned", "threw CancellationError")
    func outcomes(_ path: String) throws -> [String: [String: String]] {
        var result: [String: [String: String]] = [:]
        var current: String?
        for line in try text(path).components(separatedBy: "\n") {
            if line.hasPrefix("### ") {
                let name = String(line.dropFirst(4))
                current = name.contains(":") ? nil : name
            } else if let current, line.hasPrefix("S"), line.count > 2 {
                let parts = line.components(separatedBy: " | ")
                guard parts.count >= 3 else { continue }
                result[current, default: [:]][String(line.prefix(2))] = "\(parts[1]) | \(parts[2])"
            }
        }
        return result
    }

    @Test func recordedBatchScenarioOutcomes() throws {
        let runs = try outcomes("Experiment/scenarios.log")
        #expect(runs.keys.sorted() == ["cold-1", "cold-2", "cold-3", "pinned-1", "pinned-2", "pinned-3", "pinned-4", "pinned-5"])
        for (name, scenarios) in runs {
            #expect(scenarios["S1"] == "returned | handled=a,b,done", "\(name)")
            #expect(scenarios["S2"] == "returned | handled=a,b,done", "\(name)")
            #expect(scenarios["S3"] == "threw CancellationError | handled=", "\(name)")
        }
        let returned = runs.filter { $0.value["S4"] == "returned | handled=" }.keys.sorted()
        let threw = runs.filter { $0.value["S4"] == "threw CancellationError | handled=" }.keys.sorted()
        #expect(returned == ["cold-2", "cold-3", "pinned-1", "pinned-4"])
        #expect(threw == ["cold-1", "pinned-2", "pinned-3", "pinned-5"])
        let log = try text("Experiment/scenarios.log")
        #expect(log.contains("### cold-4: no code in the reply"))
        #expect(log.contains("### cold-5: no code in the reply"))
    }

    @Test func trialBatchScenarioOutcomes() throws {
        let runs = try outcomes("Experiment/exploratory/scenarios.log")
        #expect(runs.keys.sorted() == ["cold-2", "pinned-1", "pinned-2", "pinned-3"])
        #expect(runs.values.allSatisfy { $0["S4"] == "threw CancellationError | handled=" })
        #expect(runs.values.allSatisfy { $0["S3"] == "threw CancellationError | handled=" })
    }

    @Test func typecheckResults() throws {
        let lines = try text("Experiment/typecheck.log").components(separatedBy: "\n")
        let typechecks = lines.filter { $0.hasSuffix(": typechecks") }.map { String($0.prefix { $0 != ":" }) }
        #expect(typechecks == ["cold-1", "cold-2", "cold-3", "pinned-1", "pinned-2", "pinned-3", "pinned-4", "pinned-5"])
        #expect(lines.filter { $0.hasSuffix(": no code") }.count == 2)
        #expect(!lines.contains { $0.contains("FAILS") })
    }

    struct Reply: Decodable {
        let total_cost_usd: Double
        let num_turns: Int
        let result: String
        let modelUsage: [String: AnyCodable]
        struct AnyCodable: Decodable { init(from decoder: Decoder) throws {} }
    }

    func reply(_ name: String, in dir: String = "Experiment/runs") throws -> Reply {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("\(dir)/\(name).json"))
        return try JSONDecoder().decode(Reply.self, from: data)
    }

    @Test func modelTurnsAndCosts() throws {
        let cold = try (1...5).map { try reply("cold-\($0)") }
        let pinned = try (1...5).map { try reply("pinned-\($0)") }
        for r in cold + pinned {
            #expect(Array(r.modelUsage.keys) == ["claude-sonnet-5-6"])
            #expect(r.num_turns == 1)
        }
        let coldAverage = cold.map(\.total_cost_usd).reduce(0, +) / 5
        let pinnedAverage = pinned.map(\.total_cost_usd).reduce(0, +) / 5
        let total = (cold + pinned).map(\.total_cost_usd).reduce(0, +)
        #expect((coldAverage * 1000).rounded() == 21)      // $0.021
        #expect((pinnedAverage * 1000).rounded() == 29)    // $0.029
        #expect((total * 100).rounded() == 25)             // $0.25
        let trial = try ["cold-1", "cold-2", "cold-3", "pinned-1", "pinned-2", "pinned-3"]
            .map { try reply($0, in: "Experiment/exploratory").total_cost_usd }.reduce(0, +)
        #expect((trial * 100).rounded() == 11)             // $0.11
        #expect(((total + trial) * 100).rounded() == 36)   // $0.36
    }

    @Test func trialBatchTypecheckResults() throws {
        let lines = try text("Experiment/exploratory/typecheck.log").components(separatedBy: "\n")
        let typechecks = lines.filter { $0.hasSuffix(": typechecks") }.map { String($0.prefix { $0 != ":" }) }
        #expect(typechecks == ["cold-2", "pinned-1", "pinned-2", "pinned-3"])
        #expect(lines.filter { $0.hasSuffix(": no code") }.map { String($0.prefix { $0 != ":" }) } == ["cold-1", "cold-3"])
        #expect(!lines.contains { $0.contains("FAILS") })
    }

    @Test func trialRepliesMatchTheirJSON() throws {
        for name in ["cold-1", "cold-2", "cold-3", "pinned-1", "pinned-2", "pinned-3"] {
            let saved = try text("Experiment/exploratory/\(name).txt")
            #expect(try reply(name, in: "Experiment/exploratory").result == saved, "\(name)")
        }
    }

    @Test func fixtureRepliesMatchTheirJSON() throws {
        for name in Fixture.coldRuns + Fixture.pinnedRuns {
            #expect(try reply(name).result == (try Fixture.run(name)), "\(name)")
        }
    }
}
