import Foundation

/// To stderr: only visible when running the binary from a terminal.
func log(_ message: String) {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
}
