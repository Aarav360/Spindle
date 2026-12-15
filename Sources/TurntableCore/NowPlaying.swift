import Foundation

/// A song (or YouTube video) as the turntable shows it.
public struct Track: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var artworkURL: URL?
    /// YouTube video ID; identifies the track across polls.
    public var id: String

    public init(title: String, artist: String, album: String, artworkURL: URL?, id: String) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.id = id
    }
}

public enum PlaybackState: String, Equatable, Sendable {
    case playing
    case paused
}

/// What the player reports right now. `nil` NowPlaying means nothing is loaded.
public struct NowPlaying: Equatable, Sendable {
    public var track: Track
    public var state: PlaybackState
    /// True while an ad plays. `track` still describes the song the ad interrupted.
    public var isAd: Bool
    /// Seconds into the track; `nil` during ads, when the player's figure is unreliable.
    public var position: Double?
    public var duration: Double?

    public init(track: Track, state: PlaybackState, isAd: Bool = false, position: Double? = nil, duration: Double? = nil) {
        self.track = track
        self.state = state
        self.isAd = isAd
        self.position = position
        self.duration = duration
    }

    /// True when the two would look the same on screen (position is ignored,
    /// so the UI is not redrawn every second).
    public func looksSame(as other: NowPlaying?) -> Bool {
        guard let other else { return false }
        return track == other.track && state == other.state && isAd == other.isAd
    }
}

/// Whether the turntable can read the player.
public enum SourceStatus: Equatable, Sendable {
    case notRunning
    /// The user said no (or has not yet answered) to letting Turntable control Kaset.
    case notPermitted
    case connected
    case failed(String)
}
