import BaoEFIInfrastructure
import Foundation
import Testing

@Suite("T3.1 Running commands")
struct CommandTests {
    @Test("Arguments reach the command exactly as given", arguments: ["a b", "it's", "\"x\"", "$HOME", "", "Tiếng Việt", "a\nb", "*"])
    func arguments(text: String) async throws {
        let result = try await Command("/usr/bin/printf", ["%s", text]).run()
        #expect(result.output == text)
        #expect(result.exitCode == 0)
    }

    @Test("Output, errors and exit code are kept apart")
    func result() async throws {
        let result = try await Command("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"]).run()
        #expect(result.output == "out\n")
        #expect(result.errors == "err\n")
        #expect(result.exitCode == 3)
    }

    @Test("A lot of output on both channels does not block", .timeLimit(.minutes(1)))
    func longOutput() async throws {
        let result = try await Command("/bin/sh", ["-c", "head -c 3000000 /dev/zero | tee /dev/stderr"]).run()
        #expect(result.output.utf8.count == 3_000_000)
        #expect(result.errors.utf8.count == 3_000_000)
    }

    #if os(Linux)
    @Test("Its output files are not left open")
    func closesFiles() async throws {
        // The command tells which files these are.
        let result = try await Command("/bin/sh", ["-c", "readlink /proc/self/fd/1; readlink /proc/self/fd/2 >&2; readlink /proc/self/fd/2"]).run()
        let files = result.output.split(separator: "\n")
        try #require(files.count == 2)
        let open = try FileManager.default.contentsOfDirectory(atPath: "/proc/self/fd").compactMap { try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/fd/\($0)") }
        #expect(!open.contains { file in files.contains { file.hasPrefix($0) } })
    }
    #endif

    @Test("Extra environment is added")
    func environment() async throws {
        let result = try await Command("/bin/sh", ["-c", "echo $BAO:$PATH"], environment: ["BAO": "1"]).run()
        #expect(result.output.hasPrefix("1:/"))
    }

    @Test("A command that does not exist is an error")
    func missing() async {
        await #expect(throws: Command.CannotStart.self) { try await Command("/no/such/command", []).run() }
    }

    @Test("Cancelling stops the command", .timeLimit(.minutes(1)))
    func cancel() async throws {
        let task = Task { try await Command("/bin/sleep", ["50"]).run() }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test("A command that must finish is not stopped by cancelling")
    func uncancellable() async throws {
        let task = Task { try await Command("/bin/sh", ["-c", "sleep 1; echo done"]).run(isCancellable: false) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        #expect(try await task.value.output == "done\n")
    }
}
