import XCTest
@testable import PulseSync

final class TempoEstimatorTests: XCTestCase {
    func testDetects92BPMGroove() {
        assertDetectsTempo(targetBPM: 92.0, tolerance: 2.0)
    }

    func testDetects120BPMGroove() {
        assertDetectsTempo(targetBPM: 120.0, tolerance: 2.0)
    }

    func testDetects138BPMGroove() {
        assertDetectsTempo(targetBPM: 138.0, tolerance: 2.5)
    }

    private func assertDetectsTempo(targetBPM: Double, tolerance: Double) {
        let sampleRate = 44_100.0
        let durationSeconds = 8.0
        let audio = synthesizeKickSnareTrack(bpm: targetBPM, durationSeconds: durationSeconds, sampleRate: sampleRate)

        let estimator = TempoEstimator()
        let chunkSize = 2048
        var latestEstimate: TempoEstimator.Estimate?

        var index = 0
        while index < audio.count {
            let end = min(index + chunkSize, audio.count)
            let chunk = Array(audio[index..<end])
            if let est = estimator.process(samples: chunk, sampleRate: sampleRate) {
                latestEstimate = est
            }
            index = end
        }

        guard let estimate = latestEstimate else {
            XCTFail("Expected a tempo estimate for \(targetBPM) BPM")
            return
        }

        XCTAssertEqual(
            estimate.bpm,
            targetBPM,
            accuracy: tolerance,
            "Expected ~\(targetBPM) BPM, got \(estimate.bpm) BPM (confidence \(estimate.confidence))"
        )
        XCTAssertGreaterThan(estimate.confidence, 0.25)
    }

    /// Generates a synthetic kick + snare rhythmic pulse at `bpm` with realistic attack/decay envelopes.
    private func synthesizeKickSnareTrack(bpm: Double, durationSeconds: Double, sampleRate: Double) -> [Float] {
        let totalSamples = Int(durationSeconds * sampleRate)
        var buffer = [Float](repeating: 0, count: totalSamples)
        let samplesPerBeat = (60.0 / bpm) * sampleRate

        var beatIndex = 0
        while Double(beatIndex) * samplesPerBeat < Double(totalSamples) {
            let start = Int((Double(beatIndex) * samplesPerBeat).rounded())
            let hitLength = min(Int(0.14 * sampleRate), totalSamples - start)
            let isBackbeat = (beatIndex % 2 == 1)

            for i in 0..<hitLength {
                let t = Double(i) / sampleRate
                let env = exp(-t * 28.0)
                // Pitch-dropping kick + subtle mid-band transient on backbeats
                let kickFreq = 55.0 + 90.0 * exp(-t * 40.0)
                var sample = 0.7 * sin(2.0 * .pi * kickFreq * t) * env
                if isBackbeat {
                    sample += 0.25 * sin(2.0 * .pi * 220.0 * t) * exp(-t * 35.0)
                }
                buffer[start + i] += Float(sample)
            }
            beatIndex += 1
        }
        return buffer
    }
}
