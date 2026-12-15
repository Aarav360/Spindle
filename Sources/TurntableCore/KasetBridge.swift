import Foundation

/// Talks to Kaset with raw Apple events: the same thing `tell application "Kaset" to
/// get player info` does, without compiling AppleScript.
///
/// Every call blocks until Kaset answers, so call it off the main thread.
/// Sending to an app that is not running fails with `.notRunning`; it never launches Kaset.
public enum KasetBridge {
    public static let bundleID = MusicApp.kaset.bundleID

    /// Kaset's `get player info` command (suite `Kast`, event `info`).
    public static func playerInfoJSON(timeout: TimeInterval = 2) throws(PlayerError) -> String {
        let reply = try AppleEvents.send(
            AppleEvents.code("Kast"), AppleEvents.code("info"), to: bundleID, timeout: timeout)
        guard let json = reply?.stringValue else { throw .noReply }
        return json
    }

    static func fourCharCode(_ s: String) -> FourCharCode { AppleEvents.code(s) }
}
