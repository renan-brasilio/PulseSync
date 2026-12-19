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

    private let store = AppGroupStore()
    private let midiEngine = MIDIClockEngine()
    private let backgroundKeeper = BackgroundAudioKeeper()
    private var pollTimer: Timer?
    private var tapTimestamps: [Date] = []

    public init() {
        isMIDISourceReady = midiEngine.isReady

        midiEngine.onBeat = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.beatFlash = true
                try? await Task.sleep(nanoseconds: 90_000_000)
                self.beatFlash = false
            }
        }

        setupObservers()
        syncFromSharedState()
    }

    deinit {
        pollTimer?.invalidate()
        DarwinNotificationBridge.shared.removeObserver(PulseSyncConstants.stateChangedNotification)
        DarwinNotificationBridge.shared.removeObserver(PulseSyncConstants.broadcastStatusNotification)
    }

    private func setupObservers() {
        let onUpdate: () -> Void = { [weak self] in
            Task { @MainActor in
                self?.syncFromSharedState()
            }
        }

        DarwinNotificationBridge.shared.observe(PulseSyncConstants.stateChangedNotification, handler: onUpdate)
        DarwinNotificationBridge.shared.observe(PulseSyncConstants.broadcastStatusNotification, handler: onUpdate)

        // Lightweight periodic refresh for the live level meter and stale-broadcast detection.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.syncFromSharedState()
            }
        }
    }

    private func syncFromSharedState() {
        let state = store.read()
        let age = Date().timeIntervalSince1970 - state.updatedAt
        let broadcastAlive = state.isBroadcastActive && age < 4.0

        isBroadcastActive = broadcastAlive

        if broadcastAlive {
            backgroundKeeper.start()
        } else if !isManualTestMode {
            backgroundKeeper.stop()
        }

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
                if isMIDIRunning {
                    midiEngine.setBPM(activeBPM)
                }
            }
        }

        if isAudioPlaying {
            if !isMIDIRunning {
                isMIDIRunning = true
                midiEngine.start(bpm: activeBPM)
            }
        } else {
            if isMIDIRunning {
                isMIDIRunning = false
                midiEngine.stop()
            }
        }
    }

    // MARK: - User Controls

    public func toggleManualTest() {
        isManualTestMode.toggle()
        if isManualTestMode {
            backgroundKeeper.start()
            isMIDIRunning = true
            midiEngine.start(bpm: activeBPM)
        } else {
            isMIDIRunning = false
            midiEngine.stop()
            syncFromSharedState()
        }
    }

    public func nudgeBPM(by delta: Double) {
        isBPMLocked = true
        activeBPM = clampBPM((activeBPM + delta).rounded())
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
        if isMIDIRunning {
            midiEngine.setBPM(activeBPM)
        }
    }

    public func toggleBPMLock() {
        isBPMLocked.toggle()
        if !isBPMLocked {
            tempoMultiplier = 1.0
            syncFromSharedState()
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
        if isMIDIRunning {
            midiEngine.setBPM(activeBPM)
        }
    }

    private func clampBPM(_ value: Double) -> Double {
        min(max(value, 30.0), 260.0)
    }
}
