import Foundation

/// Ableton Link engine that synchronizes Tempo (BPM) and Transport Start/Stop state
/// with "The Metronome by Soundbrenner" on the same iPhone (or local network).
@MainActor
public final class AbletonLinkEngine: ObservableObject {
    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var isStartStopSyncEnabled: Bool = false
    @Published public private(set) var numPeers: Int = 0

    public let linkRef: ABLLinkRef

    public init(initialBPM: Double = 120.0) {
        self.linkRef = ABLLinkNew(initialBPM)
        ABLLinkSetActive(linkRef, true)
        refreshStatus()
        registerCallbacks()
    }

    deinit {
        ABLLinkSetActive(linkRef, false)
        ABLLinkDelete(linkRef)
    }

    public func setTempo(_ bpm: Double) {
        let clamped = min(max(bpm, 20.0), 300.0)
        let state = ABLLinkCaptureAppSessionState(linkRef)
        ABLLinkSetTempo(state, clamped, mach_absolute_time())
        ABLLinkCommitAppSessionState(linkRef, state)
    }

    public func setIsPlaying(_ playing: Bool, bpm: Double? = nil) {
        let now = mach_absolute_time()
        let state = ABLLinkCaptureAppSessionState(linkRef)
        if let bpm {
            let clamped = min(max(bpm, 20.0), 300.0)
            ABLLinkSetTempo(state, clamped, now)
        }
        if playing {
            ABLLinkSetIsPlayingAndRequestBeatAtTime(state, true, now, 0.0, 4.0)
        } else {
            ABLLinkSetIsPlaying(state, false, now)
        }
        ABLLinkCommitAppSessionState(linkRef, state)
    }

    public func refreshStatus() {
        isEnabled = ABLLinkIsEnabled(linkRef)
        isStartStopSyncEnabled = ABLLinkIsStartStopSyncEnabled(linkRef)
        numPeers = Int(ABLLinkNumPeers(linkRef))
    }

    private func registerCallbacks() {
        let context = Unmanaged.passUnretained(self).toOpaque()

        ABLLinkSetIsEnabledCallback(linkRef, { isEnabled, ctx in
            guard let ctx else { return }
            let engine = Unmanaged<AbletonLinkEngine>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                engine.isEnabled = isEnabled
                engine.numPeers = Int(ABLLinkNumPeers(engine.linkRef))
            }
        }, context)

        ABLLinkSetIsStartStopSyncEnabledCallback(linkRef, { enabled, ctx in
            guard let ctx else { return }
            let engine = Unmanaged<AbletonLinkEngine>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                engine.isStartStopSyncEnabled = enabled
            }
        }, context)

        ABLLinkSetNumPeersCallback(linkRef, { count, ctx in
            guard let ctx else { return }
            let engine = Unmanaged<AbletonLinkEngine>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                engine.numPeers = Int(count)
            }
        }, context)
    }
}
