import BaoEFIApplication
import BaoEFIDomain
import Foundation

public struct SystemTime: TimeSource {
    public init() {}

    public func now() async -> Timestamp {
        Timestamp(secondsSince1970: Int(Date().timeIntervalSince1970))
    }

    public func waitBeforeAskingAgain() async throws {
        try await Task.sleep(for: .seconds(1))
    }
}
