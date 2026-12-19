import Combine
import Foundation
import SwiftUI

@MainActor
public final class PulseSyncViewModel: ObservableObject {
    @Published public var isBroadcastActive: Bool = false
    @Published public var isAudioPlaying: Bool = false
    @Published public var isMIDIRunning: Bool = false
    @Published public var isMIDISourceReady: Bool = false

    @Published public var activeBPM: Double = 120.0
    @Published public var detectedBPM: Double = 0.0
    @Published public var confidence: Double = 0.0
    @Published public var levelDb: Float = -80.0

    @Published public var isBPMLocked: Bool = false
    @Published public var isManualTestMode: Bool = false
    @Published public var tempoMultiplier: Double = 1.0 // 0.5, 1.0, or 2.0
    @Published public var beatFlash: Bool = false

    public let linkEngine = AbletonLinkEngine(initialBPM: 120.0)
    private var receiver: LocalAudioStateReceiver?
    private let midiEngine = MIDIClockEngine()
    private let backgroundKeeper = BackgroundAudioKeeper()
    private var watchdogTimer: Timer?
    private var lastState: SharedAudioState = .idle
    private var tapTimestamps: [Date] = []
    private var cancellables = Set<AnyCancellable>()

    @Published public var isLinkEnabled: Bool = false
    @Published public var isLinkStartStopEnabled: Bool = false
    @Published public var linkPeerCount: Int = 0

    public init() {
        isMIDISourceReady = midiEngine.isReady

        linkEngine.$isEnabled
            .sink { [weak self] enabled in
                guard let self else { return }
                self.isLinkEnabled = enabled
                self.updateBackgroundKeeper()
            }
            .store(in: &cancellables)
        linkEngine.$isStartStopSyncEnabled
            .sink { [weak self] enabled in
                guard let self else { return }
                self.isLinkStartStopEnabled = enabled
                if enabled && self.isMIDIRunning {
                    self.linkEngine.setIsPlaying(true, bpm: self.activeBPM)
                }
            }
            .store(in: &cancellables)
        linkEngine.$numPeers
            .sink { [weak self] peers in
                guard let self else { return }
                let previous = self.linkPeerCount
                self.linkPeerCount = peers
                if peers > previous && self.isMIDIRunning {
                    self.linkEngine.setIsPlaying(true, bpm: self.activeBPM)
                }
            }
            .store(in: &cancellables)
        updateBackgroundKeeper()

        midiEngine.onBeat = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.beatFlash = true
                try? await Task.sleep(nanoseconds: 90_000_000)
                self.beatFlash = false
            }
        }

        setupReceiver()
    }

    deinit {
        watchdogTimer?.invalidate()
        receiver?.stop()
    }

    private func setupReceiver() {
        let udpReceiver = LocalAudioStateReceiver { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                self.lastState = state
                self.applySharedState(state)
            }
        }
        udpReceiver.start()
        receiver = udpReceiver

        // Detect if the broadcast extension stops unexpectedly AND keep UDP/audio self-healed.
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.receiver?.ensureListening()
                self.updateBackgroundKeeper()
                self.applySharedState(self.lastState)
            }
        }
    }

    private func applySharedState(_ state: SharedAudioState) {
        let age = Date().timeIntervalSince1970 - state.updatedAt
        let broadcastAlive = state.isBroadcastActive && age < 4.0

        isBroadcastActive = broadcastAlive
        updateBackgroundKeeper()

        if isManualTestMode {
            return
        }

        isAudioPlaying = broadcastAlive && state.isAudioPlaying
        levelDb = broadcastAlive ? state.levelDb : -80.0
        detectedBPM = broadcastAlive ? state.detectedBPM : 0.0
        confidence = broadcastAlive ? state.confidence : 0.0

        if !isBPMLocked && detectedBPM >= 40.0 {
            let scaled = clampBPM(detectedBPM * tempoMultiplier)
            if abs(scaled - activeBPM) >= 0.5 {
                activeBPM = scaled
                linkEngine.setTempo(activeBPM)
                if isMIDIRunning {
                    midiEngine.setBPM(activeBPM)
                }
            }
        }

        if isAudioPlaying {
            if !isMIDIRunning {
                isMIDIRunning = true
                midiEngine.start(bpm: activeBPM)
                linkEngine.setIsPlaying(true, bpm: activeBPM)
            }
        } else {
            if isMIDIRunning {
                isMIDIRunning = false
                midiEngine.stop()
                linkEngine.setIsPlaying(false)
            }
        }
    }

    private func updateBackgroundKeeper() {
        if isLinkEnabled || isBroadcastActive || isManualTestMode {
            backgroundKeeper.start()
        } else {
            backgroundKeeper.stop()
        }
    }

    // MARK: - User Controls

    public func toggleManualTest() {
        isManualTestMode.toggle()
        if isManualTestMode {
            backgroundKeeper.start()
            isMIDIRunning = true
            midiEngine.start(bpm: activeBPM)
            linkEngine.setIsPlaying(true, bpm: activeBPM)
        } else {
            isMIDIRunning = false
            midiEngine.stop()
            linkEngine.setIsPlaying(false)
            applySharedState(lastState)
        }
    }

    public func nudgeBPM(by delta: Double) {
        isBPMLocked = true
        activeBPM = clampBPM((activeBPM + delta).rounded())
        linkEngine.setTempo(activeBPM)
        if isMIDIRunning {
            midiEngine.setBPM(activeBPM)
        }
    }

    public func applyHalfTime() {
        if isBPMLocked || detectedBPM < 40 {
            activeBPM = clampBPM(activeBPM / 2.0)
        } else {
            tempoMultiplier = max(0.5, tempoMultiplier / 2.0)
            activeBPM = clampBPM(detectedBPM * tempoMultiplier)
        }
        linkEngine.setTempo(activeBPM)
        if isMIDIRunning {
            midiEngine.setBPM(activeBPM)
        }
    }

    public func applyDoubleTime() {
        if isBPMLocked || detectedBPM < 40 {
            activeBPM = clampBPM(activeBPM * 2.0)
        } else {
            tempoMultiplier = min(2.0, tempoMultiplier * 2.0)
            activeBPM = clampBPM(detectedBPM * tempoMultiplier)
        }
        linkEngine.setTempo(activeBPM)
        if isMIDIRunning {
            midiEngine.setBPM(activeBPM)
        }
    }

    public func toggleBPMLock() {
        isBPMLocked.toggle()
        if !isBPMLocked {
            tempoMultiplier = 1.0
            applySharedState(lastState)
        }
    }

    public func registerTap() {
        let now = Date()
        if let last = tapTimestamps.last, now.timeIntervalSince(last) > 2.2 {
            tapTimestamps.removeAll()
        }
        tapTimestamps.append(now)
        if tapTimestamps.count > 6 {
            tapTimestamps.removeFirst()
        }

        guard tapTimestamps.count >= 2 else { return }
        var intervals: [TimeInterval] = []
        for i in 1..<tapTimestamps.count {
            intervals.append(tapTimestamps[i].timeIntervalSince(tapTimestamps[i - 1]))
        }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        guard average > 0.15 else { return }

        isBPMLocked = true
        activeBPM = clampBPM((60.0 / average).rounded())
        linkEngine.setTempo(activeBPM)
        if isMIDIRunning {
            midiEngine.setBPM(activeBPM)
        }
    }

    private func clampBPM(_ value: Double) -> Double {
        min(max(value, 30.0), 260.0)
    }
}
