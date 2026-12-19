import Accelerate
import Foundation

/// Lightweight, real-time on-device BPM estimator powered by Apple Accelerate (`vDSP`).
///
/// Designed to run comfortably inside an iOS ReplayKit Broadcast Upload Extension (<50 MB RAM limit):
/// 1. Windows mono PCM frames (`frameSize = 1024`, `hopSize = 512`) and computes an FFT magnitude spectrum.
/// 2. Extracts half-wave rectified spectral flux weighted toward rhythmic bands (40 Hz – 4 kHz).
/// 3. Stores ~6 seconds of onset-strength values in a compact ring buffer (~2.5 KB).
/// 4. Periodically evaluates harmonic-enhanced autocorrelation with a perceptual tempo prior (60–195 BPM)
///    and parabolic peak interpolation for sub-BPM accuracy.
public final class TempoEstimator {
    public struct Estimate: Sendable, Equatable {
        public let bpm: Double
        public let confidence: Double
    }

    public let minBPM: Double
    public let maxBPM: Double

    private let frameSize: Int = 1024
    private let hopSize: Int = 512
    private let log2n: vDSP_Length = 10 // 2^10 = 1024

    private var fftSetup: FFTSetup?
    private var window: [Float]
    private var previousMagnitudes: [Float]
    private var sampleBuffer: [Float] = []

    private var onsetHistory: [Float] = []
    private var maxHistoryFrames: Int = 560 // ~6.5s at 44.1 kHz
    private var framesSinceLastEstimate: Int = 0
    private var estimateIntervalFrames: Int = 44 // ~0.5s

    private var currentSampleRate: Double = 44_100
    private var recentBPMs: [Double] = []
    private let smoothingWindow: Int = 5

    public private(set) var currentEstimate: Estimate?

    public init(minBPM: Double = 60.0, maxBPM: Double = 195.0) {
        self.minBPM = minBPM
        self.maxBPM = maxBPM

        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.window = [Float](repeating: 0, count: frameSize)
        vDSP_hann_window(&self.window, vDSP_Length(frameSize), Int32(vDSP_HANN_NORM))
        self.previousMagnitudes = [Float](repeating: 0, count: frameSize / 2)
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    /// Clears all buffered audio and tempo history (call when playback pauses or a new song starts).
    public func reset() {
        sampleBuffer.removeAll(keepingCapacity: true)
        onsetHistory.removeAll(keepingCapacity: true)
        previousMagnitudes = [Float](repeating: 0, count: frameSize / 2)
        recentBPMs.removeAll(keepingCapacity: true)
        framesSinceLastEstimate = 0
        currentEstimate = nil
    }

    /// Feeds mono Float32 PCM samples into the estimator.
    /// Returns a newly computed `Estimate` whenever an update window completes.
    @discardableResult
    public func process(samples: [Float], sampleRate: Double) -> Estimate? {
        guard !samples.isEmpty, sampleRate > 0 else { return nil }

        if abs(sampleRate - currentSampleRate) > 1.0 {
            currentSampleRate = sampleRate
            let envelopeRate = sampleRate / Double(hopSize)
            maxHistoryFrames = Int((envelopeRate * 6.5).rounded())
            estimateIntervalFrames = max(16, Int((envelopeRate * 0.5).rounded()))
            reset()
        }

        sampleBuffer.append(contentsOf: samples)

        var latestEstimate: Estimate?

        while sampleBuffer.count >= frameSize {
            let frame = Array(sampleBuffer[0..<frameSize])
            sampleBuffer.removeFirst(hopSize)

            let flux = computeSpectralFlux(frame: frame)
            onsetHistory.append(flux)
            if onsetHistory.count > maxHistoryFrames {
                onsetHistory.removeFirst(onsetHistory.count - maxHistoryFrames)
            }

            framesSinceLastEstimate += 1
            let minFramesForEstimate = Int((currentSampleRate / Double(hopSize)) * 2.5)

            if onsetHistory.count >= minFramesForEstimate && framesSinceLastEstimate >= estimateIntervalFrames {
                framesSinceLastEstimate = 0
                if let raw = estimateTempoFromOnsets() {
                    let smoothed = smoothEstimate(raw)
                    currentEstimate = smoothed
                    latestEstimate = smoothed
                }
            }
        }

        return latestEstimate
    }

    // MARK: - Spectral Flux Onset Detection

    private func computeSpectralFlux(frame: [Float]) -> Float {
        guard let fftSetup else { return 0 }

        var windowed = [Float](repeating: 0, count: frameSize)
        vDSP_vmul(frame, 1, window, 1, &windowed, 1, vDSP_Length(frameSize))

        let halfN = frameSize / 2
        var real = [Float](repeating: 0, count: halfN)
        var imag = [Float](repeating: 0, count: halfN)
        var magnitudes = [Float](repeating: 0, count: halfN)

        real.withUnsafeMutableBufferPointer { realPtr in
            imag.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                windowed.withUnsafeBytes { rawBytes in
                    let complexPtr = rawBytes.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complexPtr.baseAddress!, 2, &splitComplex, 1, vDSP_Length(halfN))
                }
                vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&splitComplex, 1, &magnitudes, 1, vDSP_Length(halfN))
            }
        }

        // Convert power to log-compressed magnitude for better dynamic range across genres.
        var count = Int32(halfN)
        let ones = [Float](repeating: 1.0, count: halfN)
        var scaled = [Float](repeating: 0, count: halfN)
        var gain: Float = 10.0
        vDSP_vsmul(magnitudes, 1, &gain, &scaled, 1, vDSP_Length(halfN))
        vDSP_vadd(scaled, 1, ones, 1, &scaled, 1, vDSP_Length(halfN))
        vvlog1pf(&magnitudes, &scaled, &count)

        // Focus on rhythmic frequency bins (~40 Hz to ~4500 Hz).
        let binHz = currentSampleRate / Double(frameSize)
        let lowBin = max(1, Int(40.0 / binHz))
        let highBin = min(halfN - 1, Int(4500.0 / binHz))

        var flux: Float = 0
        for bin in lowBin...highBin {
            let diff = magnitudes[bin] - previousMagnitudes[bin]
            if diff > 0 {
                // Slightly emphasize kick/bass range (40–250 Hz) for steady downbeat locking.
                let weight: Float = (Double(bin) * binHz <= 250.0) ? 1.5 : 1.0
                flux += diff * weight
            }
        }

        previousMagnitudes = magnitudes
        return flux
    }

    // MARK: - Autocorrelation Tempo Estimation

    private func estimateTempoFromOnsets() -> Estimate? {
        let n = onsetHistory.count
        guard n > 64 else { return nil }

        let envelopeRate = currentSampleRate / Double(hopSize)

        // 1. Adaptive local mean subtraction + half-wave rectification.
        let radius = max(4, Int((envelopeRate * 0.2).rounded()))
        var centered = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let start = max(0, i - radius)
            let end = min(n - 1, i + radius)
            var sum: Float = 0
            for j in start...end {
                sum += onsetHistory[j]
            }
            let mean = sum / Float(end - start + 1)
            centered[i] = max(0, onsetHistory[i] - mean)
        }

        // Normalize energy.
        var energy: Float = 0
        vDSP_dotpr(centered, 1, centered, 1, &energy, vDSP_Length(n))
        guard energy > 1e-4 else { return nil }

        // 2. Evaluate autocorrelation over lags corresponding to [minBPM, maxBPM].
        let minLag = max(4, Int(floor((60.0 * envelopeRate) / maxBPM)))
        let maxLag = min(n / 2 - 2, Int(ceil((60.0 * envelopeRate) / minBPM)))
        guard maxLag > minLag + 2 else { return nil }

        var rawCorr = [Double](repeating: 0, count: maxLag + 2)
        for lag in minLag...(maxLag + 1) {
            let count = n - lag
            var dot: Float = 0
            centered.withUnsafeBufferPointer { ptr in
                vDSP_dotpr(ptr.baseAddress!, 1, ptr.baseAddress! + lag, 1, &dot, vDSP_Length(count))
            }
            // Normalize by overlap length and total energy.
            rawCorr[lag] = Double(dot) / (Double(energy) * (Double(count) / Double(n)))
        }

        // 3. Score each candidate lag with harmonic reinforcement (2x lag) + gentle perceptual tempo prior.
        var bestLag = minLag
        var bestScore = -Double.infinity
        var scores = [Double](repeating: 0, count: maxLag + 2)

        let preferredBPM = 120.0
        let priorSigmaLog = 0.42 // Ellis-style log-tempo Gaussian prior favoring ~85-165 BPM

        for lag in minLag...maxLag {
            let bpm = (60.0 * envelopeRate) / Double(lag)
            let logDist = log2(bpm / preferredBPM)
            let prior = exp(-0.5 * (logDist * logDist) / (priorSigmaLog * priorSigmaLog))

            var harmonicScore = rawCorr[lag]
            let doubleLag = lag * 2
            if doubleLag < n / 2 {
                let count2 = n - doubleLag
                var dot2: Float = 0
                centered.withUnsafeBufferPointer { ptr in
                    vDSP_dotpr(ptr.baseAddress!, 1, ptr.baseAddress! + doubleLag, 1, &dot2, vDSP_Length(count2))
                }
                let corr2 = Double(dot2) / (Double(energy) * (Double(count2) / Double(n)))
                harmonicScore += 0.35 * corr2
            }

            let totalScore = harmonicScore * (0.35 + 0.65 * prior)
            scores[lag] = totalScore

            if totalScore > bestScore {
                bestScore = totalScore
                bestLag = lag
            }
        }

        guard bestScore > 0.05 else { return nil }

        // 4. Parabolic interpolation around the best lag for sub-frame BPM precision.
        var refinedLag = Double(bestLag)
        if bestLag > minLag && bestLag < maxLag {
            let y1 = rawCorr[bestLag - 1]
            let y2 = rawCorr[bestLag]
            let y3 = rawCorr[bestLag + 1]
            let denom = (y1 - 2.0 * y2 + y3)
            if abs(denom) > 1e-9 {
                let delta = 0.5 * (y1 - y3) / denom
                if abs(delta) <= 0.5 {
                    refinedLag += delta
                }
            }
        }

        let bpm = (60.0 * envelopeRate) / refinedLag
        let clampedBPM = min(max(bpm, minBPM), maxBPM)
        let confidence = min(1.0, max(0.0, rawCorr[bestLag] * 1.4))

        return Estimate(bpm: clampedBPM, confidence: confidence)
    }

    private func smoothEstimate(_ raw: Estimate) -> Estimate {
        // If the tempo jumped significantly (e.g. a new song started without a full pause),
        // reset the smoothing window when confidence is decent.
        if let last = recentBPMs.last, abs(raw.bpm - last) > 8.0, raw.confidence > 0.35 {
            recentBPMs = [raw.bpm]
        } else {
            recentBPMs.append(raw.bpm)
            if recentBPMs.count > smoothingWindow {
                recentBPMs.removeFirst()
            }
        }

        let sorted = recentBPMs.sorted()
        let medianBPM = sorted[sorted.count / 2]
        let roundedBPM = (medianBPM * 2.0).rounded() / 2.0 // 0.5 BPM precision
        return Estimate(bpm: roundedBPM, confidence: raw.confidence)
    }
}
