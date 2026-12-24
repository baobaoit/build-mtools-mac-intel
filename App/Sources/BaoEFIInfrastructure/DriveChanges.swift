#if canImport(DiskArbitration)
import DiskArbitration
import Foundation

/// Tells when a drive is connected, removed, mounted or unmounted.
enum DriveChanges {
    static func stream() -> AsyncStream<Void> {
        // Several changes at once, such as all partitions of one drive, need only one look.
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            guard let observer = Observer(continuation) else { return continuation.finish() }
            continuation.onTermination = { _ in observer.stop() }
        }
    }

    /// Unchecked, because DASession has no Sendable annotation. It is only used in `init` and once in `stop`.
    private final class Observer: @unchecked Sendable {
        private let session: DASession
        private let queue = DispatchQueue(label: "BaoEFI.DriveChanges")
        private let continuation: AsyncStream<Void>.Continuation

        init?(_ continuation: AsyncStream<Void>.Continuation) {
            guard let session = DASessionCreate(kCFAllocatorDefault) else { return nil }
            self.session = session
            self.continuation = continuation

            // Released in `stop`.
            let context = Unmanaged.passRetained(self).toOpaque()
            DARegisterDiskAppearedCallback(session, nil, { _, context in Observer.changed(context) }, context)
            DARegisterDiskDisappearedCallback(session, nil, { _, context in Observer.changed(context) }, context)
            DARegisterDiskDescriptionChangedCallback(session, nil, nil, { _, _, context in Observer.changed(context) }, context)
            DASessionSetDispatchQueue(session, queue)
        }

        func stop() {
            DASessionSetDispatchQueue(session, nil)
            // After the calls that are already waiting in the queue.
            queue.async { Unmanaged.passUnretained(self).release() }
        }

        private static func changed(_ context: UnsafeMutableRawPointer?) {
            guard let context else { return }
            Unmanaged<Observer>.fromOpaque(context).takeUnretainedValue().continuation.yield()
        }
    }
}
#else
/// Only macOS can tell; the tests on other systems do not need it.
enum DriveChanges {
    static func stream() -> AsyncStream<Void> {
        AsyncStream { _ in }
    }
}
#endif
