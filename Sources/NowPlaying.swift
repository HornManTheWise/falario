import Foundation
import MediaPlayer

// Makes Falario the system's "Now Playing" app, so media keys, headphone
// buttons, Control Centre and the Touch Bar's playback controls steer the
// reading, and shows the document and current chapter there.
@MainActor
final class NowPlaying {
    // The view model lives as long as the app, so the handlers hold it.
    init(vm: PDFViewModel) {
        let commands = MPRemoteCommandCenter.shared()
        // Handlers arrive on the main thread; hop explicitly for the compiler.
        commands.playCommand.addTarget { _ in
            DispatchQueue.main.async { if !vm.isPlaying { vm.play() } }
            return .success
        }
        commands.pauseCommand.addTarget { _ in
            DispatchQueue.main.async { if vm.isPlaying { vm.pause() } }
            return .success
        }
        commands.togglePlayPauseCommand.addTarget { _ in
            DispatchQueue.main.async { vm.togglePlayPause() }
            return .success
        }
        commands.stopCommand.addTarget { _ in
            DispatchQueue.main.async { vm.stop() }
            return .success
        }
        commands.nextTrackCommand.addTarget { _ in
            DispatchQueue.main.async { vm.skipForward() }
            return .success
        }
        commands.previousTrackCommand.addTarget { _ in
            DispatchQueue.main.async { vm.skipBack() }
            return .success
        }
    }

    // Title, chapter and state shown by the system.
    func update(title: String, chapter: String?, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapter ?? title,
            MPMediaItemPropertyArtist: "Falario",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if chapter != nil { info[MPMediaItemPropertyAlbumTitle] = title }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }
}
