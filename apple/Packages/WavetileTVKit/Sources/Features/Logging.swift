import Foundation
import os

/// App-wide loggers (Console: subsystem com.derrellwilliams.wavetiletv). Error text is redacted
/// in device logs by default, so nothing personal leaves the device unless you're debugging.
enum Log {
    static let library = Logger(subsystem: "com.derrellwilliams.wavetiletv", category: "library")

    /// Error text that's safe to log unredacted. A connection error's description carries the
    /// failing URL (the server's address and item IDs), so only its code is kept.
    static func publicText(_ error: any Error) -> String {
        let bridged = error as NSError
        guard bridged.domain == NSURLErrorDomain else { return "\(type(of: error)) \(bridged.code)" }
        return "\(bridged.domain) \(bridged.code)"
    }
}
