import Foundation

/// Turns the JSON from Kaset's `get player info` AppleScript command into a `NowPlaying`.
/// Format: https://github.com/sozercan/kaset/blob/main/docs/applescript.md
public enum PlayerInfoParser {
    public struct InvalidJSON: Error {}

    private struct Info: Decodable {
        struct Song: Decodable {
            let name: String?
            let artist: String?
            let album: String?
            let videoId: String?
            let artworkURL: String?
        }
        struct Video: Decodable {
            let isPlaying: Bool?
            let isAd: Bool?
            let position: Double?
            let duration: Double?
            let videoId: String?
            let title: String?
            let channel: String?
        }
        let isPlaying: Bool?
        let position: Double?
        let duration: Double?
        let isAd: Bool?
        let currentTrack: Song?
        let video: Video?
    }

    /// Returns `nil` when nothing is loaded in the player.
    public static func parse(_ json: String) throws -> NowPlaying? {
        guard let data = json.data(using: .utf8),
              let info = try? JSONDecoder().decode(Info.self, from: data) else {
            throw InvalidJSON()
        }

        // A regular YouTube video that is actually playing wins; otherwise the music player.
        if let video = info.video, video.isPlaying == true, let videoNP = nowPlaying(video) {
            return videoNP
        }
        if let song = info.currentTrack, let title = song.name, !title.isEmpty {
            let isAd = info.isAd ?? false
            let track = Track(
                title: title,
                artist: song.artist ?? "",
                album: song.album ?? "",
                artworkURL: song.artworkURL.flatMap(URL.init(string:)).map { ArtworkURL.sized($0, pixels: 600) },
                id: song.videoId ?? title
            )
            return NowPlaying(
                track: track,
                // Anything but playing (paused, buffering between songs) shows as paused.
                state: info.isPlaying == true ? .playing : .paused,
                isAd: isAd,
                position: isAd ? nil : info.position,
                duration: isAd ? nil : info.duration
            )
        }
        if let video = info.video {
            return nowPlaying(video)
        }
        return nil
    }

    private static func nowPlaying(_ video: Info.Video) -> NowPlaying? {
        guard let title = video.title, !title.isEmpty else { return nil }
        let id = video.videoId ?? title
        let isAd = video.isAd ?? false
        return NowPlaying(
            track: Track(
                title: title,
                artist: video.channel ?? "",
                album: "",
                artworkURL: video.videoId.flatMap { URL(string: "https://i.ytimg.com/vi/\($0)/hqdefault.jpg") },
                id: id
            ),
            state: video.isPlaying == true ? .playing : .paused,
            isAd: isAd,
            position: isAd ? nil : video.position,
            duration: isAd ? nil : video.duration
        )
    }
}

public enum ArtworkURL {
    /// YouTube Music artwork lives on Google image servers whose URLs end in a size
    /// such as `=w60-h60-l90-rj`. Ask for the size we draw at instead.
    public static func sized(_ url: URL, pixels: Int) -> URL {
        let s = url.absoluteString
        guard let range = s.range(of: #"=w\d+-h\d+"#, options: .regularExpression) else { return url }
        return URL(string: s.replacingCharacters(in: range, with: "=w\(pixels)-h\(pixels)")) ?? url
    }
}
