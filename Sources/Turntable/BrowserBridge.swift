import AppKit
import CryptoKit
import Foundation
import Network
import os
import TurntableCore

/// Turntable's end of the link to its browser extension: a WebSocket server on 127.0.0.1
/// that only the extension may use (checked by the connection's origin, then a token the
/// extension was given when Turntable installed it).
///
/// The extension reports the followed tab's changes as they happen; this keeps the latest
/// report and hands it to the song monitor when asked. Tabs are listed only on request
/// (when Settings shows them). Apart from that, a browser's extension pings every 20 s.
@MainActor
final class BrowserBridge {
    nonisolated static let port: UInt16 = 47391
    /// The Chrome extension's fixed ID, from the public key in its manifest.
    nonisolated static let chromeExtensionID = "mimlgejicpiopjbhfifbmeldbaamkiga"

    /// The tab being followed, and its browser. Set by `follow`; cleared when it closes.
    private(set) var followed: FollowedTab?
    /// The followed tab's latest report.
    private(set) var latest: TabState?
    /// Browsers whose extension is connected (and passed the checks).
    var connected: Set<BrowserKind> { Set(links.values.compactMap(\.browser)) }
    /// The followed tab's site needs the user's OK in the browser (toolbar button).
    private(set) var needsAccess = false

    /// A new report from the followed tab: refresh the monitor.
    var onState: (() -> Void)?
    /// The followed tab closed or left its site.
    var onClosed: ((FollowedTab) -> Void)?
    /// A browser connected or went away.
    var onConnectionsChanged: (() -> Void)?
    /// Turntable follows a tab picked by the extension itself (reconnecting to a service).
    var onFollowChanged: ((FollowedTab?) -> Void)?
    /// The user clicked the extension's button on a tab.
    var onPick: ((BrowserTab) -> Void)?

    private var listener: NWListener?
    private var links: [ObjectIdentifier: Link] = [:]
    private var tabWaiters: [(BrowserKind, [BrowserTab]) -> Void] = []
    private let token: String
    private let build: String

    private final class Link: @unchecked Sendable {
        let connection: NWConnection
        var browser: BrowserKind?
        init(_ c: NWConnection) { connection = c }
    }

    init(followed: FollowedTab?) {
        self.followed = followed
        token = Self.loadToken()
        build = Self.extensionBuild()
    }

    // MARK: - Listening

    func start() {
        guard listener == nil else { return }
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 1 << 20
        // Only the extension's own pages may connect; a web page's origin is refused before
        // the WebSocket opens.
        ws.setClientRequestHandler(.main) { _, headers in
            let origin = headers.first { $0.name.lowercased() == "origin" }?.value ?? ""
            let ok = Self.allowedOrigin(origin)
            if !ok { log.notice("browser link: refused origin \(origin, privacy: .public)") }
            return NWProtocolWebSocket.Response(status: ok ? .accept : .reject, subprotocol: nil)
        }
        let params = NWParameters.tcp
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        params.allowLocalEndpointReuse = true
        params.acceptLocalOnly = true
        do {
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in MainActor.assumeIsolated { self?.accept(c) } }
            l.stateUpdateHandler = { state in
                if case .failed(let e) = state { log.error("browser link: listener failed: \(String(describing: e), privacy: .public)") }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            log.error("browser link: can't listen: \(error.localizedDescription, privacy: .public)")
        }
    }

    nonisolated static func allowedOrigin(_ origin: String) -> Bool {
        origin == "chrome-extension://\(chromeExtensionID)"
    }

    private func accept(_ c: NWConnection) {
        let link = Link(c)
        let id = ObjectIdentifier(link)
        links[id] = link
        c.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled: self?.drop(id)
                default: break
                }
            }
        }
        c.start(queue: .main)
        receive(link, id)
        // A link that never says hello is closed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if let l = self?.links[id], l.browser == nil { l.connection.cancel() }
        }
    }

    private func receive(_ link: Link, _ id: ObjectIdentifier) {
        link.connection.receiveMessage { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, self.links[id] != nil else { return }
                if let data, !data.isEmpty {
                    if let text = String(data: data, encoding: .utf8), text.contains(#""type":"closed""#) {
                        log.notice("browser link: \(text, privacy: .public)")
                    }
                    do { self.handle(try ExtensionMessage.parse(data), from: link) } catch {
                        log.debug("browser link: dropped a message: \(String(describing: error), privacy: .public)")
                    }
                }
                if error != nil { link.connection.cancel(); return }
                self.receive(link, id)
            }
        }
    }

    private func drop(_ id: ObjectIdentifier) {
        guard let link = links.removeValue(forKey: id) else { return }
        if let b = link.browser {
            log.notice("browser link: \(b.name, privacy: .public) went away")
            onConnectionsChanged?()
        }
    }

    private func handle(_ message: ExtensionMessage, from link: Link) {
        if case .hello(let browser, _, let given, let theirBuild) = message {
            guard Self.same(given, token) else {
                log.notice("browser link: wrong token from \(browser.name, privacy: .public)")
                link.connection.cancel()
                return
            }
            // One link per browser: a newer one replaces an old one.
            for (k, l) in links where l !== link && l.browser == browser { l.connection.cancel(); links[k] = nil }
            link.browser = browser
            log.notice("browser link: \(browser.name, privacy: .public) connected")
            if browser == .chrome, theirBuild != build, installChromeExtension() != nil {
                // Older files than this Turntable's: the folder is up to date now, so reload.
                log.notice("browser link: the Chrome extension is out of date (\(theirBuild, privacy: .public)); reloading it")
                send(.reload, to: link)
                return
            }
            // Tell it what to follow (it remembers, but Turntable may have changed its mind).
            if let f = followed, f.browser == browser {
                if f.tabId >= 0 { send(.follow(tabId: f.tabId), to: link) }
                else if let s = f.service { send(.followService(s), to: link) }
            } else {
                send(.unfollow, to: link)
            }
            onConnectionsChanged?()
            return
        }
        guard let browser = link.browser else { link.connection.cancel(); return }   // hello first
        switch message {
        case .hello: break
        case .ping: send(.pong, to: link)
        case .pong: break
        case .tabs(let tabs):
            let waiters = tabWaiters
            tabWaiters = []
            waiters.forEach { $0(browser, tabs.filter { $0.browser == browser }) }
        case .state(let s):
            guard let f = followed, f.browser == browser, f.tabId == s.tabId else {
                // The extension found a tab of the service to reconnect to: that's the one now.
                if let f = followed, f.browser == browser, f.tabId == -1, s.service == f.service {
                    adopt(s, browser: browser)
                }
                return
            }
            needsAccess = false
            latest = s
            onState?()
        case .needsAccess(let tabId):
            guard let f = followed, f.browser == browser, f.tabId == tabId else { return }
            needsAccess = true
            onConnectionsChanged?()
        case .pick(let tab):
            guard tab.browser == browser else { return }
            onPick?(tab)
        case .closed(let tabId):
            guard let f = followed, f.browser == browser, f.tabId == tabId else { return }
            log.notice("browser link: the followed tab closed")
            followed = nil
            latest = nil
            onClosed?(f)
        }
    }

    private func adopt(_ s: TabState, browser: BrowserKind) {
        let f = FollowedTab(browser: browser, tabId: s.tabId, service: s.service, host: "", title: s.title)
        followed = f
        latest = s
        onFollowChanged?(f)
        onState?()
    }

    // MARK: - Asking the extension

    /// The followed tab's song now, its position moved on to `date`.
    func nowPlaying(at date: Date = Date()) -> NowPlaying? {
        latest?.nowPlaying(at: date)
    }

    /// True while there's a tab to follow and its browser is connected.
    var isLive: Bool {
        guard let f = followed, f.tabId >= 0 else { return false }
        return connected.contains(f.browser)
    }

    /// Every open tab in the connected browsers. Waits up to a second for them to answer.
    func listTabs() async -> [BrowserTab] {
        let browsers = connected
        guard !browsers.isEmpty else { return [] }
        return await withCheckedContinuation { continuation in
            var result: [BrowserTab] = []
            var waiting = browsers
            var done = false
            let finish = {
                guard !done else { return }
                done = true
                continuation.resume(returning: result)
            }
            tabWaiters.append { browser, tabs in
                result += tabs
                waiting.remove(browser)
                if waiting.isEmpty { finish() }
            }
            for b in browsers { send(.listTabs, to: b) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish() }
        }
    }

    /// Follows `tab`: the extension marks it and reports what it plays.
    func follow(_ tab: FollowedTab) {
        if let old = followed, old.browser != tab.browser { send(.unfollow, to: old.browser) }
        followed = tab
        latest = nil
        needsAccess = false
        send(.follow(tabId: tab.tabId), to: tab.browser)
        onState?()
    }

    /// Follows the next tab of `service` that starts playing, in `browser`.
    func reconnect(to service: MusicService, in browser: BrowserKind) {
        followed = FollowedTab(browser: browser, tabId: -1, service: service, host: "", title: "")
        latest = nil
        send(.followService(service), to: browser)
    }

    func unfollow() {
        if let f = followed { send(.unfollow, to: f.browser) }
        followed = nil
        latest = nil
        onState?()
    }

    /// The followed tab's browser quit: its tab IDs mean nothing after a restart.
    func browserQuit(_ browser: BrowserKind) {
        guard let f = followed, f.browser == browser else { return }
        followed = nil
        latest = nil
        if f.tabId >= 0 { onClosed?(f) }
    }

    private func send(_ m: AppMessage, to browser: BrowserKind) {
        guard let link = links.values.first(where: { $0.browser == browser }) else { return }
        send(m, to: link)
    }

    private func send(_ m: AppMessage, to link: Link) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "message", metadata: [meta])
        link.connection.send(content: m.json, contentContext: context, isComplete: true, completion: .idempotent)
    }

    // MARK: - The token and the installed extension

    private nonisolated static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// A random secret, made once and kept. The extension is given it when installed.
    private static func loadToken() -> String {
        let defaults = UserDefaults.standard   // not the scratch settings of a test launch
        if let t = defaults.string(forKey: "browserToken"), t.count == 32 { return t }
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let t = bytes.map { String(format: "%02x", $0) }.joined()
        defaults.set(t, forKey: "browserToken")
        return t
    }

    /// Where the extension's files ship: in the app, or (during development) the repo.
    static var extensionSource: URL? {
        var candidates: [URL] = []
        if let res = Bundle.main.resourceURL { candidates.append(res.appending(path: "Extension")) }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        candidates.append(repo.appending(path: "Extension"))
        return candidates.first { FileManager.default.fileExists(atPath: $0.appending(path: "background.js").path) }
    }

    /// The folder Chrome loads the extension from ("Load unpacked").
    static var chromeFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "Turntable/Chrome Extension")
    }

    private static let shipped = ["background.js", "content.js", "icons/icon16.png", "icons/icon32.png",
                                  "icons/icon48.png", "icons/icon128.png"]

    /// A short fingerprint of the extension's files, so a changed extension can be spotted.
    private static func extensionBuild() -> String {
        guard let src = extensionSource else { return "none" }
        var h = SHA256()
        for f in shipped + ["manifest.chrome.json"] {
            if let d = try? Data(contentsOf: src.appending(path: f)) { h.update(data: d) }
        }
        return h.finalize().prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// Puts the Chrome extension, with this Mac's token, where Chrome loads it from, and
    /// asks a connected copy to reload if its files changed. Returns the folder.
    @discardableResult
    func installChromeExtension() -> URL? {
        guard let src = Self.extensionSource else { return nil }
        let dst = Self.chromeFolder
        let fm = FileManager.default
        let config = "const TURNTABLE = { port: \(Self.port), token: \"\(token)\", build: \"\(build)\" };\n"
        if (try? String(contentsOf: dst.appending(path: "config.js"), encoding: .utf8)) == config { return dst }
        do {
            try fm.createDirectory(at: dst.appending(path: "icons"), withIntermediateDirectories: true)
            for f in Self.shipped {
                let to = dst.appending(path: f)
                try? fm.removeItem(at: to)
                try fm.copyItem(at: src.appending(path: f), to: to)
            }
            let manifest = dst.appending(path: "manifest.json")
            try? fm.removeItem(at: manifest)
            try fm.copyItem(at: src.appending(path: "manifest.chrome.json"), to: manifest)
            try config.write(to: dst.appending(path: "config.js"), atomically: true, encoding: .utf8)
            // Owner only: the token is in there.
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dst.path)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dst.appending(path: "config.js").path)
            log.notice("browser link: installed the Chrome extension (\(self.build, privacy: .public))")
            if connected.contains(.chrome) { send(.reload, to: .chrome) }
            return dst
        } catch {
            log.error("browser link: can't install the Chrome extension: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
