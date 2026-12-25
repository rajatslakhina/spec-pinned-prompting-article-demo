import Foundation
@testable import SpecPin

enum Fixture {
    static func text(_ name: String) throws -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures") else {
            throw FixtureError.missing(name)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    static func run(_ name: String) throws -> String {
        try text("runs/\(name).txt")
    }

    static let coldRuns = ["cold-1", "cold-2", "cold-3", "cold-4", "cold-5"]
    static let pinnedRuns = ["pinned-1", "pinned-2", "pinned-3", "pinned-4", "pinned-5"]

    /// The Swift code block of a recorded reply, or nil when it has none.
    static func code(ofRun name: String) throws -> String? {
        let reply = try run(name)
        guard let start = reply.range(of: "```swift\n"),
              let end = reply.range(of: "```", range: start.upperBound..<reply.endIndex) else { return nil }
        return String(reply[start.upperBound..<end.lowerBound])
    }
}

enum FixtureError: Error {
    case missing(String)
}
