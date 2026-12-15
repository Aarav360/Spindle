import CoreServices
import Foundation
import os

public enum KasetError: Error, Equatable {
    case notRunning
    case notPermitted
    case timedOut
    case noReply
    case appleEvent(Int)

    init(code: Int) {
        switch code {
        case -600, -609: self = .notRunning          // procNotFound, connectionInvalid
        case -1743, -1744: self = .notPermitted       // errAEEventNotPermitted, errAEEventWouldRequireUserConsent
        case -1712: self = .timedOut                  // errAETimeout
        default: self = .appleEvent(code)
        }
    }
}

/// Talks to Kaset with raw Apple events: the same thing `tell application "Kaset" to
/// get player info` does, without compiling AppleScript.
///
/// Every call blocks until Kaset answers, so call it off the main thread.
/// Sending to an app that is not running fails with `.notRunning`; it never launches Kaset.
public enum KasetBridge {
    public static let bundleID = "com.sertacozercan.Kaset"

    private static let permissionGranted = OSAllocatedUnfairLock(initialState: false)

    /// Kaset's `get player info` command (suite `Kast`, event `info`).
    public static func playerInfoJSON(timeout: TimeInterval = 2) throws(KasetError) -> String {
        try ensurePermission()
        let event = NSAppleEventDescriptor.appleEvent(
            withEventClass: fourCharCode("Kast"),
            eventID: fourCharCode("info"),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: bundleID),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: timeout)
        } catch {
            let code = (error as NSError).code
            if KasetError(code: code) == .notPermitted { permissionGranted.withLock { $0 = false } }
            throw KasetError(code: code)
        }
        if let code = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, code != 0 {
            throw KasetError(code: Int(code))
        }
        guard let json = reply.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else {
            throw .noReply
        }
        return json
    }

    /// Asks macOS whether Turntable may control Kaset. The first time, this shows the
    /// system's "Turntable wants to control Kaset" dialog and waits for the answer.
    public static func ensurePermission() throws(KasetError) {
        if permissionGranted.withLock({ $0 }) { return }
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { throw .noReply }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, true)
        guard status == noErr else { throw KasetError(code: Int(status)) }
        permissionGranted.withLock { $0 = true }
    }

    static func fourCharCode(_ s: String) -> FourCharCode {
        s.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
    }
}
