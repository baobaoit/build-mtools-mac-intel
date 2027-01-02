/// The checks that must all pass before anything is written (docs/PLAN.md, section 4).
public enum Check: Hashable, Sendable, CaseIterable {
    case fileSystem, freeSpace, matchesFolder, undamagedFiles, declaredFiles, bundledDrivers, bootMenuFiles, vault, serials, logSetting, ocvalidate
}

public struct CheckReport: Hashable, Sendable {
    private let results: [Check: [Problem]]

    /// - Parameter results: what each check found. A check that did not run must be left out.
    public init(_ results: [Check: [Problem]]) {
        self.results = results
    }

    public func problems(of check: Check) -> [Problem] { results[check] ?? [] }
    public var problems: [Problem] { Check.allCases.flatMap { results[$0] ?? [] } }
    public var notRun: [Check] { Check.allCases.filter { results[$0] == nil } }
    public var passed: Bool { problems.isEmpty && notRun.isEmpty }
}
