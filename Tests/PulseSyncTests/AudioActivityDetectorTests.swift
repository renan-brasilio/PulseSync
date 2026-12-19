import XCTest
@testable import PulseSync

final class AudioActivityDetectorTests: XCTestCase {
    func testAutoStartAndAutoPauseWithHysteresis() {
        let detector = AudioActivityDetector(
            config: .init(
                startThresholdDb: -45,
                stopThresholdDb: -55,
                startHoldSeconds: 0.15,
                stopHoldSeconds: 0.60
            )
        )

        let sampleRate = 44_100.0
        let chunkFrames = 4_410 // 0.1s per chunk
        let silence = [Float](repeating: 0, count: chunkFrames)
        let active = (0..<chunkFrames).map { i in
            0.2 * sinf(2.0 * .pi * 440.0 * Float(i) / Float(sampleRate))
        }

        // Initially silent -> stays paused
        var out = detector.process(samples: silence, sampleRate: sampleRate)
        XCTAssertFalse(out.isPlaying)
        XCTAssertFalse(out.didStateChange)

        // 0.1s of audio -> not yet past 0.15s hold
        out = detector.process(samples: active, sampleRate: sampleRate)
        XCTAssertFalse(out.isPlaying)

        // 0.2s total -> transitions to playing
        out = detector.process(samples: active, sampleRate: sampleRate)
        XCTAssertTrue(out.isPlaying)
        XCTAssertTrue(out.didStateChange)

        // Brief 0.2s dip (like a breakdown) -> stays playing
        for _ in 0..<2 {
            out = detector.process(samples: silence, sampleRate: sampleRate)
            XCTAssertTrue(out.isPlaying)
        }

        // Resume audio resets silence counter
        out = detector.process(samples: active, sampleRate: sampleRate)
        XCTAssertTrue(out.isPlaying)

        // Sustained silence (0.7s > 0.6s hold) -> auto-pauses
        var paused = false
        for _ in 0..<7 {
            out = detector.process(samples: silence, sampleRate: sampleRate)
            if !out.isPlaying && out.didStateChange {
                paused = true
                break
            }
        }
        XCTAssertTrue(paused)
        XCTAssertFalse(detector.isPlaying)
    }
}
