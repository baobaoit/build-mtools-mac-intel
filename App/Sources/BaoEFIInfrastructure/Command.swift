import Foundation
import Synchronization

public struct CommandResult: Sendable {
    public let exitCode: Int32
    public let outputData: Data
    public let errorData: Data

    public var output: String { String(decoding: outputData, as: UTF8.self) }
    public var errors: String { String(decoding: errorData, as: UTF8.self) }
}

/// A command line tool with its arguments. No shell is involved, so nothing needs quoting.
public struct Command: Sendable {
    public struct CannotStart: Error {
        public let command: String
    }

    let executable: String
    let arguments: [String]
    let environment: [String: String]

    public init(_ executable: String, _ arguments: [String], environment: [String: String] = [:]) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }

    /// - Parameter isCancellable: if false, the command always runs to its end. Commands that
    ///   change anything of value must not be cancellable, because cancelling kills them.
    public func run(isCancellable: Bool = true) async throws -> CommandResult {
        // Files instead of pipes: long output cannot block the command, and a process
        // that it leaves behind cannot keep us waiting.
        let folder = try TemporaryFolder()
        let output = folder.url.appending(path: "output"), errors = folder.url.appending(path: "errors")
        let running = RunningProcess()
        let exitCode: Int32
        if isCancellable {
            exitCode = try await withTaskCancellationHandler {
                try await start(running, output, errors)
            } onCancel: {
                running.cancel()
            }
            try Task.checkCancellation()
        } else {
            exitCode = try await start(running, output, errors)
        }
        return CommandResult(exitCode: exitCode, outputData: try Data(contentsOf: output), errorData: try Data(contentsOf: errors))
    }

    private func start(_ running: RunningProcess, _ output: URL, _ errors: URL) async throws -> Int32 {
        try Data().write(to: output)
        try Data().write(to: errors)
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        let outputHandle = try FileHandle(forWritingTo: output), errorHandle = try FileHandle(forWritingTo: errors)
        // The process may stay in memory for long after its end, and its files would stay open with it.
        defer { try? outputHandle.close(); try? errorHandle.close() }
        process.standardOutput = outputHandle
        process.standardError = errorHandle
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { ended in
                running.end()
                continuation.resume(returning: ended.terminationReason == .exit ? ended.terminationStatus : 128 + ended.terminationStatus)
            }
            do {
                guard try running.start({ try process.run(); return process.processIdentifier }) else { throw CancellationError() }
            } catch let error as CancellationError {
                continuation.resume(throwing: error)
            } catch {
                continuation.resume(throwing: CannotStart(command: executable))
            }
        }
    }
}

/// Makes sure that cancelling reaches the command whenever it comes, and never another process.
private final class RunningProcess: Sendable {
    private enum State {
        case waiting, running(pid_t), cancelled, ended
    }

    private let state = Mutex(State.waiting)

    /// Returns false, without starting anything, if it was already cancelled.
    func start(_ launch: () throws -> pid_t) throws -> Bool {
        try state.withLock { state in
            guard case .waiting = state else { return false }
            state = .running(try launch())
            return true
        }
    }

    func cancel() {
        state.withLock { state in
            // Commands can inherit a mask that blocks SIGTERM, so only this one is reliable.
            if case .running(let id) = state { kill(id, SIGKILL) } else { state = .cancelled }
        }
    }

    func end() {
        state.withLock { $0 = .ended }
    }
}

/// A folder that disappears with the last reference to it.
final class TemporaryFolder: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "BaoEFI-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}
