import Foundation
import Testing
@testable import TurntableCore

/// A fake player: hands back queued replies in order.
final class FakePlayer: @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [Result<String, Error>]
    init(_ replies: [Result<String, Error>]) { self.replies = replies }
    func next() throws -> String {
        try lock.withLock { replies.isEmpty ? .success("{}") : replies.removeFirst() }.get()
    }
}

@MainActor
@Suite("Polling the player")
struct NowPlayingMonitorTests {
    let playing = PlayerInfoParserTests.playing
    var paused: String {
        playing.replacingOccurrences(of: #""isPlaying":true,"isPaused":false"#, with: #""isPlaying":false,"isPaused":true"#)
    }

    func monitor(_ player: FakePlayer, running: Bool = true) -> (NowPlayingMonitor, Counter) {
        let m = NowPlayingMonitor(fetch: { _ in try PlayerInfoParser.parse(player.next()) }, candidates: { running ? [.kaset] : [] })
        let counter = Counter()
        m.onChange = { counter.value += 1 }
        return (m, counter)
    }

    @Test func estimatesPositionBetweenPolls() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let player = FakePlayer([.success(playing), .success(paused)])
        let m = NowPlayingMonitor(fetch: { _ in try PlayerInfoParser.parse(player.next()) }, candidates: { [.kaset] }, now: { clock })
        await m.refresh()
        #expect(m.estimatedPosition() == 45.2)
        clock += 2.5
        #expect(abs(m.estimatedPosition()! - 47.7) < 1e-9)   // playing: the clock runs on
        await m.refresh()
        clock += 10
        #expect(m.estimatedPosition() == 45.2)                 // paused: it stays put
        m.stop()
    }

    @Test func pollsFastWhilePlayingAndSlowWhilePaused() async {
        let (m, _) = monitor(FakePlayer([.success(playing), .success(paused)]))
        #expect(await m.refresh() == PollPolicy.playing)
        #expect(m.status == .connected)
        #expect(await m.refresh() == PollPolicy.paused)
        m.stop()
    }

    @Test func onlyNotifiesWhenSomethingVisibleChanges() async {
        let later = playing.replacingOccurrences(of: #""position":45.2"#, with: #""position":46.2"#)
        let (m, changes) = monitor(FakePlayer([.success(playing), .success(later), .success(paused)]))
        await m.refresh()   // first song: change
        await m.refresh()   // same song, one second later: no change
        await m.refresh()   // paused: change
        #expect(changes.value == 2)
        m.stop()
    }

    @Test func stopsPollingWhenPlayerIsNotRunning() async {
        let (m, _) = monitor(FakePlayer([]), running: false)
        #expect(await m.refresh() == nil)
        #expect(m.status == .notRunning)
        #expect(m.nowPlaying == nil)
    }

    @Test func keepsTryingWhenPlayerJustLaunched() async {
        let (m, _) = monitor(FakePlayer([.failure(PlayerError.notRunning)]))
        #expect(await m.refresh() == PollPolicy.failed)
        m.stop()
    }

    @Test func permissionDeniedRetriesSlowly() async {
        let (m, _) = monitor(FakePlayer([.failure(PlayerError.notPermitted)]))
        #expect(await m.refresh() == PollPolicy.notPermitted)
        #expect(m.status == .notPermitted)
        m.stop()
    }

    @Test func quitClearsState() async {
        let (m, _) = monitor(FakePlayer([.success(playing)]))
        await m.refresh()
        #expect(m.nowPlaying != nil)
        m.sourceDidQuit()
        #expect(m.nowPlaying == nil)
        #expect(m.status == .notRunning)
    }

    @Test func badReplyKeepsLastSong() async {
        let (m, _) = monitor(FakePlayer([.success(playing), .success("Player not available")]))
        await m.refresh()
        #expect(await m.refresh() == PollPolicy.failed)
        #expect(m.nowPlaying?.track.title == "So What")
        m.stop()
    }
}

@MainActor final class Counter { var value = 0 }
