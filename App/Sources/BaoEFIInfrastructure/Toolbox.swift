import Foundation

/// The command line tools the app runs, found through its own search path only.
public struct Toolbox: Sendable {
    let efiSafe: String
    /// Where running writes leave their locks.
    let locks: URL
    /// An app that is opened from Finder has no language set, and without one mtools
    /// replaces every letter outside ASCII in file names.
    let environment: [String: String]

    public init(efiSafe: String, path: String, locks: URL = URL(filePath: "/var/run")) {
        self.efiSafe = efiSafe
        self.locks = locks
        #if os(macOS)
        environment = ["PATH": path, "LC_ALL": "en_US.UTF-8"]
        #else
        environment = ["PATH": path, "LC_ALL": "C.UTF-8"]
        #endif
    }

    func command(_ name: String, _ arguments: [String]) -> Command {
        Command("/usr/bin/env", [name] + arguments, environment: environment)
    }

    /// Runs a tool and throws if it reports an error.
    @discardableResult
    func run(_ name: String, _ arguments: [String]) async throws -> CommandResult {
        let result = try await command(name, arguments).run()
        guard result.exitCode == 0 else { throw ToolFailure(tool: name, result: result) }
        return result
    }
}

public struct ToolFailure: Error, CustomStringConvertible {
    public let tool: String
    public let exitCode: Int32
    public let message: String

    init(tool: String, result: CommandResult) {
        self.init(tool: tool, exitCode: result.exitCode, message: result.errors.isEmpty ? result.output : result.errors)
    }

    init(tool: String, exitCode: Int32 = 0, message: String) {
        self.tool = tool
        self.exitCode = exitCode
        self.message = message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var description: String { "\(tool): \(message.isEmpty ? "error \(exitCode)" : message)" }
}
