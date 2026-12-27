import Foundation
import Testing
@testable import TurntableCore

@Suite("Talking to the browser extension")
struct BrowserProtocolTests {
    func parse(_ json: String) throws -> ExtensionMessage { try ExtensionMessage.parse(Data(json.utf8)) }

    @Test func helloNeedsTheRightVersion() throws {
        #expect(try parse(#"{"type":"hello","v":1,"browser":"chrome","version":"1.0","token":"abc"}"#)
            == .hello(browser: .chrome, version: "1.0", token: "abc", build: ""))
        #expect(try parse(#"{"type":"hello","v":1,"browser":"safari","version":"1.0","token":"abc","build":"f00"}"#)
            == .hello(browser: .safari, version: "1.0", token: "abc", build: "f00"))
        #expect(throws: (any Error).self) { try parse(#"{"type":"hello","v":2,"browser":"chrome","version":"1.0","token":"abc"}"#) }
        #expect(throws: (any Error).self) { try parse(#"{"type":"hello","browser":"chrome","version":"1.0","token":"abc"}"#) }
        #expect(throws: (any Error).self) { try parse(#"{"type":"hello","v":1,"browser":"firefox","version":"1","token":"a"}"#) }
    }

    @Test func dropsWhatItDoesntKnow() {
        #expect(throws: (any Error).self) { try parse(#"{"type":"surprise"}"#) }
        #expect(throws: (any Error).self) { try parse(#"[1,2]"#) }
        #expect(throws: (any Error).self) { try parse("not json") }
        #expect(throws: (any Error).self) { try parse(#"{"type":"closed"}"#) }   // no tab
    }

    @Test func simpleMessages() throws {
        #expect(try parse(#"{"type":"ping"}"#) == .ping)
        #expect(try parse(#"{"type":"pong"}"#) == .pong)
        #expect(try parse(#"{"type":"closed","tabId":42}"#) == .closed(tabId: 42))
        #expect(try parse(#"{"type":"needsAccess","tabId":3}"#) == .needsAccess(tabId: 3))
        #expect(try parse(#"{"type":"pick","tab":{"browser":"chrome","tabId":3,"windowId":1,"title":"x","url":"https://www.youtube.com/watch?v=1"}}"#)
            == .pick(BrowserTab(browser: .chrome, tabId: 3, windowId: 1, title: "x", url: "https://www.youtube.com/watch?v=1")))
    }

    @Test func tabsFillInWhatsMissing() throws {
        let m = try parse(#"""
        {"type":"tabs","tabs":[
          {"browser":"chrome","tabId":7,"windowId":3,"title":"◉ Song | YouTube Music","url":"https://music.youtube.com/watch?v=x","playing":true},
          {"browser":"chrome","tabId":8,"windowId":3,"windowIndex":2,"url":"https://example.com/"}]}
        """#)
        guard case .tabs(let tabs) = m else { Issue.record("not tabs"); return }
        #expect(tabs.count == 2)
        #expect(tabs[0].service == .youtubeMusic)
        #expect(tabs[0].cleanTitle == "Song | YouTube Music")
        #expect(tabs[0].windowIndex == 1)
        #expect(tabs[1].service == nil)
        #expect(tabs[1].title == "")
        #expect(!tabs[1].playing)
        #expect(tabs[0].id == "chrome:7")
    }

    @Test func knowsTheMusicServices() {
        #expect(MusicService(url: "https://music.youtube.com/watch?v=abc") == .youtubeMusic)
        #expect(MusicService(url: "https://open.spotify.com/") == .spotify)
        #expect(MusicService(url: "https://music.apple.com/us/album/1") == .appleMusic)
        #expect(MusicService(url: "https://beta.music.apple.com/") == .appleMusic)   // a subdomain
        #expect(MusicService(url: "https://someband.bandcamp.com/album/x") == .bandcamp)
        #expect(MusicService(url: "https://www.deezer.com/en/") == .deezer)
        #expect(MusicService(url: "https://music.amazon.co.uk/") == .amazonMusic)
        #expect(MusicService(url: "https://www.youtube.com/watch?v=abc") == nil)     // picked by hand only
        #expect(MusicService(url: "http://music.youtube.com/") == nil)                // https only
        #expect(MusicService(url: "https://notspotify.com/") == nil)
        #expect(MusicService(url: "https://open.spotify.com.evil.example/") == nil)
        #expect(MusicService.allCases.count == 9)
    }

    @Test func theMarkComesOff() {
        #expect(TabMark.strip("◉ Song") == "Song")
        #expect(TabMark.strip("◉ ◉ Song") == "Song")
        #expect(TabMark.strip("Song ◉ x") == "Song ◉ x")
    }

    @Test func appMessages() throws {
        func object(_ m: AppMessage) throws -> [String: Any] {
            try JSONSerialization.jsonObject(with: m.json) as! [String: Any]
        }
        #expect(try object(.listTabs)["type"] as? String == "listTabs")
        #expect(try object(.follow(tabId: 9))["tabId"] as? Int == 9)
        let s = try object(.followService(.spotify))
        #expect(s["type"] as? String == "follow")
        #expect(s["service"] as? String == "spotify")
        #expect(s["hosts"] as? [String] == ["open.spotify.com"])
        #expect(try object(.unfollow)["v"] as? Int == 1)
    }

    @Test func followedTabLabel() {
        let tab = BrowserTab(browser: .chrome, tabId: 1, windowId: 1, title: "◉ x", url: "https://music.youtube.com/")
        #expect(FollowedTab(tab).label == "YouTube Music in Chrome")
        #expect(FollowedTab(tab).title == "x")
        let other = BrowserTab(browser: .safari, tabId: 2, windowId: 1, title: "y", url: "https://www.youtube.com/watch")
        #expect(FollowedTab(other).label == "www.youtube.com in Safari")
    }
}

@Suite("A tab's report")
struct TabStateTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func state(_ extra: String) throws -> TabState {
        let json = #"{"type":"state","tabId":5,"service":"youtubeMusic","title":"Gun To My Head","artist":"Malcolm Todd","album":"Do That Again","reportedAt":1800000000000"# + extra + "}"
        guard case .state(let s) = try ExtensionMessage.parse(Data(json.utf8)) else { throw CancellationError() }
        return s
    }

    @Test func readsAReport() throws {
        let s = try state(#","artworkURL":"https://yt3.example/a.jpg","position":15.9,"duration":170,"playing":true,"trackKey":"yt:abc""#)
        let np = try #require(s.nowPlaying(at: t0))
        #expect(np.track.title == "Gun To My Head")
        #expect(np.track.artist == "Malcolm Todd")
        #expect(np.track.id == "yt:abc")
        #expect(np.track.artworkURL?.host() == "yt3.example")
        #expect(np.state == .playing)
        #expect(np.position == 15.9)
        #expect(np.duration == 170)
    }

    @Test func movesOnWhilePlaying() throws {
        let s = try state(#","position":10,"duration":170,"playing":true"#)
        #expect(s.position(at: t0 + 2.5) == 12.5)
        #expect(s.position(at: t0 - 5) == 10)        // never backwards
        #expect(s.position(at: t0 + 500) == 170)     // never past the end
        let fast = try state(#","position":10,"duration":170,"playing":true,"playbackRate":2"#)
        #expect(fast.position(at: t0 + 2) == 14)
    }

    @Test func standsStillWhenPausedOrBuffering() throws {
        #expect(try state(#","position":10,"playing":false"#).position(at: t0 + 3) == 10)
        let buffering = try state(#","position":10,"playing":true,"buffering":true"#)
        #expect(buffering.position(at: t0 + 3) == 10)
        #expect(buffering.nowPlaying(at: t0)?.state == .playing)   // the record keeps turning
    }

    @Test func distrustsOddValues() throws {
        // JSON.stringify turns NaN into null; a page could send anything.
        let s = try state(#","position":-4,"duration":null,"playbackRate":1e9,"artworkURL":"javascript:alert(1)","playing":true"#)
        #expect(s.position == nil)
        #expect(s.duration == nil)
        #expect(s.playbackRate == 16)
        #expect(s.artworkURL == nil)
        let clamped = try state(#","position":200,"duration":170"#)
        #expect(clamped.position == 170)
        #expect(try state(#","duration":0"#).duration == nil)
        #expect(throws: (any Error).self) {
            try ExtensionMessage.parse(Data(#"{"type":"state","tabId":1,"title":"x","reportedAt":-1}"#.utf8))
        }
    }

    @Test func makesUpAKeyWhenTheSiteHasNone() throws {
        #expect(try state("").trackKey == "youtubeMusic|Gun To My Head|Malcolm Todd")
    }

    @Test func adsHaveNoPosition() throws {
        let s = try state(#","position":3,"duration":15,"playing":true,"isAd":true"#)
        #expect(s.nowPlaying(at: t0)?.isAd == true)
        #expect(s.nowPlaying(at: t0)?.position == nil)
    }

    @Test func nothingToShowWithoutATitle() throws {
        let json = #"{"type":"state","tabId":5,"title":"  ","reportedAt":1800000000000,"playing":true}"#
        guard case .state(let s) = try ExtensionMessage.parse(Data(json.utf8)) else { return }
        #expect(s.nowPlaying(at: t0) == nil)
    }
}

/// A browser tab feeding the monitor: it pushes, so nothing polls.
@MainActor
@Suite("Following a browser tab")
struct BrowserMonitorTests {
    final class Tab: @unchecked Sendable {
        var state: TabState?
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
    }

    func report(_ tab: Tab, position: Double, playing: Bool, key: String = "a") {
        tab.state = TabState(tabId: 1, service: .youtubeMusic, title: "Song " + key, artist: "Artist", position: position,
                             duration: 200, playing: playing, trackKey: key, reportedAt: tab.clock)
    }

    func monitor(_ tab: Tab, connected: @escaping () -> Bool = { true }) -> NowPlayingMonitor {
        NowPlayingMonitor(sources: { [tab] _ in await MainActor.run { tab.state?.nowPlaying(at: tab.clock) } },
                          candidates: { connected() ? [.browserTab] : [] }, now: { tab.clock })
    }

    @Test func neverPolls() async {
        let tab = Tab()
        report(tab, position: 10, playing: true)
        let m = monitor(tab)
        m.watched = true
        #expect(await m.refresh() == nil)        // not even while watched
        #expect(m.source == .browserTab)
        #expect(m.app == nil)
        #expect(m.status == .connected)
        tab.state = nil
        #expect(await m.refresh() == nil)        // nothing loaded: still no poll
        m.stop()
    }

    @Test func positionRunsOnBetweenPushesAndNeverBack() async {
        let tab = Tab()
        report(tab, position: 10, playing: true)
        let m = monitor(tab)
        await m.refresh()
        tab.clock += 3
        #expect(m.estimatedPosition() == 13)
        // A push with nothing new (the same report) changes nothing.
        await m.refresh()
        #expect(m.estimatedPosition() == 13)
        tab.clock += 1
        #expect(m.estimatedPosition() == 14)
        m.stop()
    }

    @Test func aHeldPauseShowsWithoutAnotherPush() async {
        let tab = Tab()
        report(tab, position: 50, playing: true)
        let m = monitor(tab)
        await m.refresh()
        tab.clock += 2
        // A seek: paused, far from where it was. Held back, and one look is booked for when
        // the hold runs out.
        report(tab, position: 120, playing: false)
        let next = await m.refresh()
        #expect(m.nowPlaying?.state == .playing)
        #expect(next == PauseHold.afterSeek)
        // The tab says nothing more: the booked look shows the pause.
        tab.clock += PauseHold.afterSeek
        #expect(await m.refresh() == nil)
        #expect(m.nowPlaying?.state == .paused)
        m.stop()
    }

    @Test func aRealPauseShowsAtOnce() async {
        let tab = Tab()
        report(tab, position: 50, playing: true)
        let m = monitor(tab)
        await m.refresh()
        tab.clock += 10
        report(tab, position: 60, playing: false)
        #expect(await m.refresh() == nil)
        #expect(m.nowPlaying?.state == .paused)
        m.stop()
    }

    @Test func theBrowserGoingAwayClears() async {
        let tab = Tab()
        var connected = true
        report(tab, position: 50, playing: true)
        let m = monitor(tab, connected: { connected })
        await m.refresh()
        connected = false
        #expect(await m.refresh() == nil)
        #expect(m.nowPlaying == nil)
        #expect(m.status == .notRunning)
        m.stop()
    }
}
