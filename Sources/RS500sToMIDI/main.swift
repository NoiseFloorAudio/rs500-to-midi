import AppKit
import RS500Core

let support = URL.applicationSupportDirectory.appending(path: "RS500sToMIDI")
try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
// The global reference keeps the lock for as long as the process lives.
let instanceLock = InstanceLock(path: support.appending(path: "instance.lock").path)
guard instanceLock != nil else {
    log("another copy is already running (or the lock cannot be created): exiting")
    exit(0)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
