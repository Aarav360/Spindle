import Foundation
import Testing
@testable import TurntableCore

@MainActor
@Suite("Reading more than one music app")
struct MusicAppTests {
    func song(_ title: String, _ state: PlaybackState) -> NowPlaying {
        NowPlaying(track: Track(title: title, artist: "A", album: "", artworkURL: nil, id: title), state: state)
    }

    @Test func thePlayingAppWins() async {
        let paused = song("Paused one", .paused), playing = song("Playing one", .playing)
        let m = NowPlayingMonitor(fetch: { app in app == .kaset ? paused : playing },
                                  candidates: { [.kaset, .spotify] })
        await m.refresh()
        #expect(m.app == .spotify)
        #expect(m.nowPlaying?.track.title == "Playing one")
        m.stop()
    }

    @Test func aPausedSongBeatsAnIdleApp() async {
        let paused = song("Paused one", .paused)
        let m = NowPlayingMonitor(fetch: { app in app == .appleMusic ? paused : nil },
                                  candidates: { [.kaset, .appleMusic] })
        await m.refresh()
        #expect(m.app == .appleMusic)
        #expect(m.status == .connected)
        m.stop()
    }

    @Test func anAppThatSaysNoDoesNotHideOneThatAnswers() async {
        let playing = song("Playing one", .playing)
        let m = NowPlayingMonitor(fetch: { app in
            if app == .spotify { throw PlayerError.notPermitted }
            return playing
        }, candidates: { [.spotify, .appleMusic] })
        await m.refresh()
        #expect(m.app == .appleMusic)
        #expect(m.status == .connected)
        m.stop()
    }

    @Test func reportsTheErrorWhenNoAppAnswers() async {
        let m = NowPlayingMonitor(fetch: { _ in throw PlayerError.notPermitted }, candidates: { [.spotify] })
        await m.refresh()
        #expect(m.status == .notPermitted)
        #expect(m.app == .spotify)
        m.stop()
    }

    @Test func noRunningAppMeansNotRunning() async {
        let m = NowPlayingMonitor(fetch: { _ in nil }, candidates: { [] })
        #expect(await m.refresh() == nil)
        #expect(m.status == .notRunning)
    }

    @Test func buildsTheSameSpecifierAsAppleScript() {
        // `name of current track`
        let spec = AppleEvents.property("pnam", of: AppleEvents.property("pTrk"))
        #expect(spec.descriptorType == AppleEvents.code("obj "))
        #expect(spec.forKeyword(AppleEvents.code("form"))?.enumCodeValue == AppleEvents.code("prop"))
        #expect(spec.forKeyword(AppleEvents.code("seld"))?.typeCodeValue == AppleEvents.code("pnam"))
        let container = spec.forKeyword(AppleEvents.code("from"))
        #expect(container?.forKeyword(AppleEvents.code("seld"))?.typeCodeValue == AppleEvents.code("pTrk"))
        #expect(container?.forKeyword(AppleEvents.code("from"))?.descriptorType == AppleEvents.code("null"))
        // `artwork 1 of …`
        let art = AppleEvents.element("cArt", index: 1, of: AppleEvents.property("pTrk"))
        #expect(art.forKeyword(AppleEvents.code("want"))?.typeCodeValue == AppleEvents.code("cArt"))
        #expect(art.forKeyword(AppleEvents.code("seld"))?.int32Value == 1)
    }

    @Test func knowsTheAppsByBundleID() {
        #expect(MusicApp(bundleID: "com.spotify.client") == .spotify)
        #expect(MusicApp(bundleID: "com.apple.Music") == .appleMusic)
        #expect(MusicApp(bundleID: "com.example.other") == nil)
        #expect(KasetBridge.bundleID == "com.sertacozercan.Kaset")
    }
}
