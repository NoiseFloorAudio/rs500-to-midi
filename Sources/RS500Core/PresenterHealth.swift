/// What to do at each periodic recheck of the presenter. The mapping can be lost
/// (a service that arrives late, another program overwriting it) without macOS notifying.
public enum PresenterHealth {
    public enum Action: Equatable, Sendable {
        case open     // permission granted and the HID manager is not open: open or retry
        case mute     // presenter present: reapply the mapping
        case release  // permission revoked: give the keys back and close
        case idle
    }

    public static func action(permitted: Bool, isOpen: Bool, hasDevice: Bool) -> Action {
        guard permitted else { return isOpen ? .release : .idle }
        guard isOpen else { return .open }
        return hasDevice ? .mute : .idle
    }
}
