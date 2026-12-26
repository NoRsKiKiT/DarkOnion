import Foundation
import MediaPlayer

/// Connects active WKWebView video/audio playback to iOS Lock Screen & Control Center
/// (Play, Pause, Toggle, Skip ±10s, and timeline scrubber).
@MainActor
final class MediaNowPlayingService {
    static let shared = MediaNowPlayingService()

    private var commandsInstalled = false
    private var lastTitle: String = ""
    private var lastHost: String = ""
    private var lastDuration: Double = 0
    private var lastCurrentTime: Double = 0
    private var lastIsPlaying: Bool = false

    private init() {}

    func installCommandsIfNeeded() {
        guard !commandsInstalled else { return }
        commandsInstalled = true
        let cc = MPRemoteCommandCenter.shared()

        cc.playCommand.isEnabled = true
        cc.playCommand.addTarget { _ in
            Task { @MainActor in BrowserStore.shared.mediaPlayCommand?() }
            return .success
        }

        cc.pauseCommand.isEnabled = true
        cc.pauseCommand.addTarget { _ in
            Task { @MainActor in BrowserStore.shared.mediaPauseCommand?() }
            return .success
        }

        cc.togglePlayPauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.addTarget { _ in
            Task { @MainActor in BrowserStore.shared.mediaTogglePlayCommand?() }
            return .success
        }

        cc.skipForwardCommand.isEnabled = true
        cc.skipForwardCommand.preferredIntervals = [10]
        cc.skipForwardCommand.addTarget { _ in
            Task { @MainActor in BrowserStore.shared.videoSeekCommand?(10) }
            return .success
        }

        cc.skipBackwardCommand.isEnabled = true
        cc.skipBackwardCommand.preferredIntervals = [10]
        cc.skipBackwardCommand.addTarget { _ in
            Task { @MainActor in BrowserStore.shared.videoSeekCommand?(-10) }
            return .success
        }

        cc.changePlaybackPositionCommand.isEnabled = true
        cc.changePlaybackPositionCommand.addTarget { event in
            guard let pos = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = pos.positionTime
            Task { @MainActor in BrowserStore.shared.mediaSeekToCommand?(target) }
            return .success
        }
    }

    func update(title: String, host: String, duration: Double, currentTime: Double, isPlaying: Bool) {
        installCommandsIfNeeded()
        lastTitle = title.isEmpty ? "DarkOnion Media" : title
        lastHost = host
        lastDuration = max(0, duration.isFinite ? duration : 0)
        lastCurrentTime = max(0, currentTime.isFinite ? currentTime : 0)
        lastIsPlaying = isPlaying

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: lastTitle,
            MPMediaItemPropertyArtist: host.isEmpty ? "DarkOnion" : host,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: lastCurrentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if lastDuration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = lastDuration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        lastIsPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
