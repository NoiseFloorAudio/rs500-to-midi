import Darwin

/// Only one copy running: with two, the second one quitting would give back
/// to the system the keys the first one still needs muted.
public final class InstanceLock {
    private let descriptor: Int32

    /// `nil` if another instance holds the lock or the file cannot be created.
    public init?(path: String) {
        let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }
}
