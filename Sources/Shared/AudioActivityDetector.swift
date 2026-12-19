import Accelerate
import Foundation

/// Hysteresis-based RMS audio activity detector that reliably distinguishes active music playback
/// from silence/pause without chattering during quiet song intros or brief breakdowns.
public final class AudioActivityDetector {
    public struct Configuration: Sendable {
        /// Audio level (dBFS) above which audio is considered active.
        public var startThresholdDb: Float
        /// Audio level (dBFS) below which audio is considered silent.
        public var stopThresholdDb: Float
        /// Continuous duration above `startThresholdDb` required to transition to playing.
        public var startHoldSeconds: Double
        /// Continuous duration below `stopThresholdDb` required to transition to paused.
        public var stopHoldSeconds: Double

        public init(
            startThresholdDb: Float = -46.0,
            stopThresholdDb: Float = -54.0,
            startHoldSeconds: Double = 0.15,
            stopHoldSeconds: Double = 0.90
        ) {
            self.startThresholdDb = startThresholdDb
            self.stopThresholdDb = stopThresholdDb
            self.startHoldSeconds = startHoldSeconds
            self.stopHoldSeconds = stopHoldSeconds
        }
    }

    public struct Output: Sendable, Equatable {
        public let isPlaying: Bool
        public let levelDb: Float
        public let didStateChange: Bool
    }

    public private(set) var config: Configuration
    public private(set) var isPlaying: Bool = false
    public private(set) var lastLevelDb: Float = -80.0

    private var activeAccumulatedSeconds: Double = 0
    private var silentAccumulatedSeconds: Double = 0

    public init(config: Configuration = Configuration()) {
        self.config = config
    }

    public func reset() {
        isPlaying = false
        lastLevelDb = -80.0
        activeAccumulatedSeconds = 0
        silentAccumulatedSeconds = 0
    }

    /// Processes a mono Float32 PCM buffer and returns the updated playback state.
    public func process(samples: [Float], sampleRate: Double) -> Output {
        guard !samples.isEmpty, sampleRate > 0 else {
            return Output(isPlaying: isPlaying, levelDb: lastLevelDb, didStateChange: false)
        }

        let duration = Double(samples.count) / sampleRate
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))

        let db: Float = rms > 1e-6 ? max(-80.0, 20.0 * log10f(rms)) : -80.0
        lastLevelDb = db

        let previousState = isPlaying

        if !isPlaying {
            if db >= config.startThresholdDb {
                activeAccumulatedSeconds += duration
                if activeAccumulatedSeconds >= config.startHoldSeconds {
                    isPlaying = true
                    silentAccumulatedSeconds = 0
                }
            } else {
                activeAccumulatedSeconds = 0
            }
        } else {
            if db <= config.stopThresholdDb {
                silentAccumulatedSeconds += duration
                if silentAccumulatedSeconds >= config.stopHoldSeconds {
                    isPlaying = false
                    activeAccumulatedSeconds = 0
                }
            } else {
                silentAccumulatedSeconds = 0
            }
        }

        return Output(
            isPlaying: isPlaying,
            levelDb: db,
            didStateChange: isPlaying != previousState
        )
    }
}
