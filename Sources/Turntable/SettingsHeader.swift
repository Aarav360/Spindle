import AppKit
import SwiftUI
import TurntableCore

/// The Turntable mark: a record with an amber label on a walnut tile.
struct BrandMark: View {
    var size: CGFloat

    var body: some View {
        if let icon = NSImage(named: "AppIcon") {
            // The app icon itself, in the built app; its tile already has a margin and shadow.
            Image(nsImage: icon).resizable().frame(width: size * 1.22, height: size * 1.22)
                .frame(width: size, height: size)
        } else {
            drawn
        }
    }

    /// A simpler drawing of the icon, for runs outside the built app.
    private var drawn: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.22, blue: 0.12), Color(red: 0.15, green: 0.09, blue: 0.05)],
                                     startPoint: .top, endPoint: .bottom))
            MiniRecord(art: nil, size: size * 0.8, labelColour: Color(red: 0.90, green: 0.50, blue: 0.22))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.25), radius: size * 0.06, y: size * 0.03)
    }
}

/// A small vinyl record: grooves, a sheen, and the album art (or a plain colour) as its label.
struct MiniRecord: View {
    var art: NSImage?
    var size: CGFloat
    var labelColour = Color(red: 0.52, green: 0.10, blue: 0.08)

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.07))
            ForEach(0..<5, id: \.self) { i in
                Circle()
                    .stroke(Color.white.opacity(0.06), lineWidth: max(0.5, size * 0.006))
                    .frame(width: size * (0.92 - CGFloat(i) * 0.09))
            }
            Circle()
                .fill(AngularGradient(colors: [.clear, .white.opacity(0.16), .clear, .clear, .white.opacity(0.12), .clear],
                                      center: .center))
            Group {
                if let art {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    labelColour
                }
            }
            .frame(width: size * 0.36, height: size * 0.36)
            .clipShape(Circle())
            Circle().fill(Color(white: 0.85)).frame(width: max(2, size * 0.035))
        }
        .frame(width: size, height: size)
    }
}

/// The song and Kaset's state, for the headers that show them.
struct NowPlayingInfo {
    var title: String
    var artist: String
    var status: String
    var playing: Bool
    var art: NSImage?

    @MainActor init(_ m: DisplayModel) {
        let np = m.nowPlaying
        title = np.map { $0.isAd ? "Advertisement" : $0.track.title } ?? "Nothing playing"
        artist = np?.track.artist ?? ""
        playing = np?.state == .playing
        art = np == nil ? nil : m.artwork
        let name = m.appName
        switch m.status {
        case .notRunning: status = m.source.app.map { "\($0.name) isn't open" } ?? "No music app open"
        case .notPermitted: status = "Needs permission"
        case .failed: status = "Can't reach \(name)"
        case .connected: status = np == nil ? "\(name) is open" : (playing ? "Playing in \(name)" : "Paused in \(name)")
        }
    }
}

struct StatusPill: View {
    var text: String
    var on: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(on ? Color.green : Color.secondary).frame(width: 7, height: 7)
            Text(text).font(.caption.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}

/// The top of every Settings page: a wide strip of the current scene, with the name,
/// the song and Kaset's state over it.
struct SceneBanner: View {
    var image: NSImage?
    var info: NowPlayingInfo

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color(red: 0.2, green: 0.24, blue: 0.18)
                }
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 12) {
                BrandMark(size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Turntable").font(.title2.weight(.bold)).foregroundStyle(.white)
                    Text(info.artist.isEmpty ? info.title : "\(info.title) · \(info.artist)")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                }
                Spacer()
                StatusPill(text: info.status, on: info.playing).foregroundStyle(.white)
            }
            .padding(16)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
