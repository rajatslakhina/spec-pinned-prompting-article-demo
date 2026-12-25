import Foundation
import Testing
import SpecPin

/// Opt-in: SPECPIN_SCAN_DIR=/path/to/your/Sources swift test --filter ScanYourSources
/// Fails on any error-severity finding and on any file it can't lex, prints
/// review findings, and skips .build, build and DerivedData. Skipped when the
/// variable is unset, so it never breaks a normal `swift test`.
@Suite struct ScanYourSources {
    static let directory = ProcessInfo.processInfo.environment["SPECPIN_SCAN_DIR"]

    @Test(.enabled(if: directory != nil, "set SPECPIN_SCAN_DIR to run"))
    func noCancellationTrapsInYourSources() throws {
        let root = URL(fileURLWithPath: try #require(Self.directory))
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var scanned = 0
        let skipped: Set<String> = [".build", "build", "DerivedData"]
        for case let url as URL in files {
            if skipped.contains(url.lastPathComponent) {
                files.skipDescendants()
                continue
            }
            guard url.pathExtension == "swift" else { continue }
            let source = try String(contentsOf: url, encoding: .utf8)
            guard !source.unicodeScalars.allSatisfy({ $0.properties.isWhitespace }) else { continue }
            scanned += 1
            let findings: [TrapFinding]
            do {
                findings = try TrapScanner().scan(source: source)
            } catch {
                Issue.record("\(url.path): could not scan: \(error)")
                continue
            }
            for finding in findings {
                let place = "\(url.path):\(finding.line)"
                if finding.severity == .error {
                    Issue.record("\(place): \(finding.rule.rawValue): \(finding.rule.explanation)")
                } else {
                    print("review \(place): \(finding.rule.rawValue)")
                }
            }
        }
        #expect(scanned > 0, "no Swift files under \(root.path)")
    }
}
