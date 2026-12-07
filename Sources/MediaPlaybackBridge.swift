import Cocoa
import MediaPlayer
import WebKit

@MainActor
final class MediaPlaybackBridge: NSObject, WKScriptMessageHandler {
    static let messageHandlerName = "siloMedia"

    private weak var webView: WKWebView?
    private var sleepActivity: NSObjectProtocol?
    private var isPlaying = false

    func attach(to webView: WKWebView) {
        self.webView = webView
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageHandlerName)
        webView.configuration.userContentController.add(self, name: Self.messageHandlerName)
        configureRemoteCommands()
    }

    func detach() {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageHandlerName)
        clearRemoteCommands()
        endSleepAssertion()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any] else { return }
        let playing = body["playing"] as? Bool ?? false
        let title = body["title"] as? String ?? "Silo Media Player"
        let duration = body["duration"] as? Double ?? 0
        let currentTime = body["currentTime"] as? Double ?? 0
        let playbackRate = body["playbackRate"] as? Double ?? 1.0

        updatePlaybackState(
            playing: playing,
            title: title,
            duration: duration,
            currentTime: currentTime,
            playbackRate: playbackRate
        )
    }

    private func updatePlaybackState(
        playing: Bool,
        title: String,
        duration: Double,
        currentTime: Double,
        playbackRate: Double
    ) {
        isPlaying = playing
        if playing {
            beginSleepAssertion()
        } else {
            endSleepAssertion()
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "Silo Media Player" : title,
            MPMediaItemPropertyMediaType: MPMediaType.anyVideo.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, currentTime),
            MPNowPlayingInfoPropertyPlaybackRate: playing ? playbackRate : 0.0,
        ]
        if duration.isFinite && duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }

        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = playing ? .playing : .paused
    }

    // MARK: - Sleep Prevention

    private func beginSleepAssertion() {
        guard sleepActivity == nil else { return }
        sleepActivity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .userInitiated],
            reason: "Playing media in Silo Media Player"
        )
    }

    private func endSleepAssertion() {
        guard let activity = sleepActivity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        sleepActivity = nil
    }

    // MARK: - Media Keys / Control Center

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.removeTarget(nil)
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendCommand("play") }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.removeTarget(nil)
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendCommand("pause") }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendCommand("toggle") }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.removeTarget(nil)
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendCommand("next") }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.removeTarget(nil)
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendCommand("previous") }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [30]
        center.skipForwardCommand.removeTarget(nil)
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 30
            Task { @MainActor in self?.sendSeekOffset(interval) }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.removeTarget(nil)
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in self?.sendSeekOffset(-interval) }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = posEvent.positionTime
            Task { @MainActor in self?.sendSeekAbsolute(position) }
            return .success
        }
    }

    private func clearRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        for command: MPRemoteCommand in [
            center.playCommand,
            center.pauseCommand,
            center.togglePlayPauseCommand,
            center.nextTrackCommand,
            center.previousTrackCommand,
            center.skipForwardCommand,
            center.skipBackwardCommand,
            center.changePlaybackPositionCommand,
        ] {
            command.removeTarget(nil)
            command.isEnabled = false
        }
    }

    private func sendCommand(_ command: String) {
        webView?.evaluateJavaScript("window.__siloMediaCommand && window.__siloMediaCommand('\(command)');", completionHandler: nil)
    }

    private func sendSeekOffset(_ delta: TimeInterval) {
        webView?.evaluateJavaScript("window.__siloMediaSeekOffset && window.__siloMediaSeekOffset(\(delta));", completionHandler: nil)
    }

    private func sendSeekAbsolute(_ time: TimeInterval) {
        webView?.evaluateJavaScript("window.__siloMediaSeekTo && window.__siloMediaSeekTo(\(time));", completionHandler: nil)
    }
}
