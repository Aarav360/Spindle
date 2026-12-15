import CoreServices
import Foundation
import os

public enum PlayerError: Error, Equatable {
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

    /// The app can't be reached at all, as opposed to one property it couldn't give.
    var isAboutTheApp: Bool { self == .notRunning || self == .notPermitted || self == .timedOut }
}

/// Raw Apple events, so reading a player needs no AppleScript compiler and no `osascript`
/// process. Every call blocks until the app answers: call these off the main thread.
/// Events go only to apps that are already running; they never launch one.
public enum AppleEvents {
    private static let permitted = OSAllocatedUnfairLock(initialState: Set<String>())

    /// Sends one event and returns the reply's direct object (`nil` if it has none).
    public static func send(_ eventClass: FourCharCode, _ eventID: FourCharCode, to bundleID: String,
                            directObject: NSAppleEventDescriptor? = nil,
                            timeout: TimeInterval = 2) throws(PlayerError) -> NSAppleEventDescriptor? {
        try ensurePermission(bundleID)
        let event = NSAppleEventDescriptor.appleEvent(
            withEventClass: eventClass, eventID: eventID,
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: bundleID),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        if let directObject { event.setParam(directObject, forKeyword: keyDirectObject) }
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: timeout)
        } catch {
            let e = PlayerError(code: (error as NSError).code)
            if e == .notPermitted { _ = permitted.withLock { $0.remove(bundleID) } }
            throw e
        }
        if let code = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, code != 0 {
            throw PlayerError(code: Int(code))
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject)
    }

    /// `get <specifier>`: the standard Get Data event.
    public static func get(_ specifier: NSAppleEventDescriptor, from bundleID: String) throws(PlayerError) -> NSAppleEventDescriptor? {
        try send(code("core"), code("getd"), to: bundleID, directObject: specifier)
    }

    /// Like `get`, but a property the app can't give (a radio stream has no duration, say)
    /// comes back as `nil`. Only "can't reach the app" errors are thrown.
    public static func optional(_ specifier: NSAppleEventDescriptor, from bundleID: String) throws(PlayerError) -> NSAppleEventDescriptor? {
        do { return try get(specifier, from: bundleID) } catch {
            if error.isAboutTheApp { throw error }
            return nil
        }
    }

    /// Asks macOS whether Turntable may control the app. The first time, this shows the
    /// system's "Turntable wants to control …" dialog and waits for the answer.
    public static func ensurePermission(_ bundleID: String) throws(PlayerError) {
        if permitted.withLock({ $0.contains(bundleID) }) { return }
        guard let desc = NSAppleEventDescriptor(bundleIdentifier: bundleID).aeDesc else { throw .noReply }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, true)
        guard status == noErr else { throw PlayerError(code: Int(status)) }
        _ = permitted.withLock { $0.insert(bundleID) }
    }

    // MARK: - Object specifiers

    /// The application itself, the outermost container.
    public static var application: NSAppleEventDescriptor { .null() }

    /// `<property> of <container>`, e.g. `current track of application`.
    public static func property(_ code: String, of container: NSAppleEventDescriptor = application) -> NSAppleEventDescriptor {
        specifier(want: NSAppleEventDescriptor(typeCode: self.code("prop")), form: "prop",
                  data: NSAppleEventDescriptor(typeCode: self.code(code)), container: container)
    }

    /// `<class> <index> of <container>`, e.g. `artwork 1 of current track`.
    public static func element(_ classCode: String, index: Int32, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(want: NSAppleEventDescriptor(typeCode: code(classCode)), form: "indx",
                  data: NSAppleEventDescriptor(int32: index), container: container)
    }

    private static func specifier(want: NSAppleEventDescriptor, form: String, data: NSAppleEventDescriptor,
                                  container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let spec = NSAppleEventDescriptor.record().coerce(toDescriptorType: code("obj "))!
        spec.setDescriptor(want, forKeyword: code("want"))
        spec.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        spec.setDescriptor(data, forKeyword: code("seld"))
        spec.setDescriptor(container, forKeyword: code("from"))
        return spec
    }

    public static func code(_ s: String) -> FourCharCode {
        s.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
    }
}
