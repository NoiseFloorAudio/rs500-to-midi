/// A single-use HID connection.
public protocol HIDLink: AnyObject {
    func open() -> Int32   // IOReturn: 0 is success
    func close()
}

/// Each attempt gets a fresh connection, because `IOHIDManager` cannot be reopened: closing it removes it from the run loop
/// and it stops notifying, and after a failed `open` the next one returns success without opening anything.
public final class LinkHolder<Link: HIDLink> {
    private var link: Link?
    private let make: () -> Link

    public init(make: @escaping () -> Link) { self.make = make }

    public var isOpen: Bool { link != nil }

    public func open() -> Int32 {
        guard link == nil else { return 0 }
        let fresh = make()
        let result = fresh.open()
        guard result == 0 else {
            fresh.close()
            return result
        }
        link = fresh
        return 0
    }

    public func close() {
        link?.close()
        link = nil
    }
}
