import BaoEFIApplication
import BaoEFIDomain

/// The last write in a log of `efi-safe`. The format is described in the script.
public struct WriteLog: Sendable {
    public let stage: Stage?
    /// Nil until the writer has written its last line.
    public let outcome: WriteOutcome?
    /// False only if it is certain that nothing was written. `efi-safe` makes sure that its log has
    /// reached the disk before the first write, so this also holds after a power failure.
    public let mayHaveWritten: Bool

    public init(_ text: String) {
        // What follows the last line break may still be half a line.
        let complete = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
        let lines = complete.lastIndex { $0.hasPrefix("--- ") }.map { complete[$0...] } ?? complete[...]
        let reports = lines.filter { $0.hasPrefix("@ ") }.map { $0.split(separator: " ").dropFirst().map(String.init) }

        mayHaveWritten = reports.contains { $0.first != "checking" && $0.prefix(2) != ["result", "not-written"] }
        stage = reports.compactMap { Self.stages[$0.first ?? ""] }.last
        if lines.contains("finished") {
            let result = reports.last { $0.first == "result" }.map { Array($0.dropFirst()) } ?? []
            outcome = Self.outcome(result)
        } else {
            outcome = nil
        }
    }

    private static let stages: [String: Stage] = [
        "checking": .checking, "reading": .reading, "writing": .writing, "verifying": .verifying, "restoring": .restoring,
    ]

    private static func outcome(_ result: [String]) -> WriteOutcome {
        switch (result.first, result.dropFirst().first) {
        case ("written", _): .written
        case ("restored", _): .restored
        case ("rolled-back", _): .rolledBack
        case ("damaged", _): .damaged
        case ("not-written", "blocked"): .notWritten(.blocked)
        case ("not-written", "changed"): .notWritten(.changed)
        case ("not-written", "busy"): .notWritten(.busy)
        case ("not-written", "stopped"): .notWritten(.appClosed)
        case ("not-written", _): .notWritten(.other)
        // Not a result this app knows, so assume the worst.
        default: .interrupted
        }
    }
}
