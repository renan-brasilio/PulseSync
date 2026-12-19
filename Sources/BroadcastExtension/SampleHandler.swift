import CoreMedia
import Foundation
import ReplayKit

/// ReplayKit Broadcast Upload Extension that receives internal iOS system audio (`audioApp`)
/// from Spotify, YouTube, Apple Music, or any other app—without using the microphone.
///
/// Runs a lightweight `vDSP` silence detector + tempo estimator well within iOS's 50 MB
/// extension memory limit and publishes live playback & BPM state to the main PulseSync app
/// over App Groups + Darwin Notifications.
final class SampleHandler: RPBroadcastSampleHandler {
    private let sender = LocalAudioStateSender()
    private let activityDetector = AudioActivityDetector()
    private let tempoEstimator = TempoEstimator()

    private var lastPublishedState = SharedAudioState.idle
    private var lastPublishTime: TimeInterval = 0
    private var lastAudioBufferTime: TimeInterval = 0
    private var lastKnownBPM: Double = 0
    private var lastConfidence: Double = 0
    private let stateQueue = DispatchQueue(label: "com.pulsesync.broadcast.state")
    private var silenceTimer: DispatchSourceTimer?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        stateQueue.async { [weak self] in
            guard let self else { return }
            self.activityDetector.reset()
            self.tempoEstimator.reset()
            self.lastKnownBPM = 0
            self.lastConfidence = 0
            self.lastAudioBufferTime = 0

            let initial = SharedAudioState(
                isBroadcastActive: true,
                isAudioPlaying: false,
                detectedBPM: 0,
                confidence: 0,
                levelDb: -80,
                sampleRate: 44_100,
                updatedAt: Date().timeIntervalSince1970
            )
            self.publish(initial)
            self.startSilenceWatchdog()
        }
    }

    override func broadcastPaused() {
        stateQueue.async { [weak self] in
            guard let self else { return }
            self.activityDetector.reset()
            self.tempoEstimator.reset()
            let paused = SharedAudioState(
                isBroadcastActive: true,
                isAudioPlaying: false,
                detectedBPM: self.lastKnownBPM,
                confidence: 0,
                levelDb: -80,
                sampleRate: self.lastPublishedState.sampleRate,
                updatedAt: Date().timeIntervalSince1970
            )
            self.publish(paused)
        }
    }

    override func broadcastResumed() {
        stateQueue.async { [weak self] in
            guard let self else { return }
            self.activityDetector.reset()
            self.tempoEstimator.reset()
        }
    }

    override func broadcastFinished() {
        stateQueue.sync {
            self.stopSilenceWatchdog()
            self.activityDetector.reset()
            self.tempoEstimator.reset()
            self.publish(.idle)
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        // Only inspect internal app audio; skip video & microphone frames immediately to keep RAM tiny.
        guard sampleBufferType == .audioApp else { return }
        guard let extracted = extractMonoFloatSamples(from: sampleBuffer) else { return }

        stateQueue.async { [weak self] in
            guard let self else { return }
            let now = Date().timeIntervalSince1970
            self.lastAudioBufferTime = now

            let activity = self.activityDetector.process(samples: extracted.samples, sampleRate: extracted.sampleRate)

            var didBPMChange = false
            if activity.isPlaying {
                if let estimate = self.tempoEstimator.process(samples: extracted.samples, sampleRate: extracted.sampleRate) {
                    if abs(estimate.bpm - self.lastKnownBPM) >= 0.5 || abs(estimate.confidence - self.lastConfidence) >= 0.15 {
                        self.lastKnownBPM = estimate.bpm
                        self.lastConfidence = estimate.confidence
                        didBPMChange = true
                    }
                }
            } else if activity.didStateChange {
                // Reset tempo history on pause so the next song locks onto its tempo quickly.
                self.tempoEstimator.reset()
                self.lastConfidence = 0
            }

            let shouldThrottlePublish = (now - self.lastPublishTime) >= 0.12 // ~8 Hz meter updates

            if activity.didStateChange || didBPMChange || shouldThrottlePublish {
                let state = SharedAudioState(
                    isBroadcastActive: true,
                    isAudioPlaying: activity.isPlaying,
                    detectedBPM: self.lastKnownBPM,
                    confidence: self.lastConfidence,
                    levelDb: activity.levelDb,
                    sampleRate: extracted.sampleRate,
                    updatedAt: now
                )
                self.publish(state)
            }
        }
    }

    /// iOS ReplayKit stops delivering `.audioApp` buffers completely when Spotify/YouTube pauses.
    /// This timer detects the buffer gap within ~0.45s to trigger Auto-Pause and keeps a heartbeat
    /// alive so the main app knows system audio capture is still active.
    private func startSilenceWatchdog() {
        stopSilenceWatchdog()
        let timer = DispatchSource.makeTimerSource(queue: stateQueue)
        timer.schedule(deadline: .now() + 0.15, repeating: 0.15)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now = Date().timeIntervalSince1970
            let gap = now - self.lastAudioBufferTime

            if self.lastPublishedState.isAudioPlaying && gap >= 0.45 {
                self.activityDetector.reset()
                self.tempoEstimator.reset()
                self.lastConfidence = 0
                let paused = SharedAudioState(
                    isBroadcastActive: true,
                    isAudioPlaying: false,
                    detectedBPM: self.lastKnownBPM,
                    confidence: 0,
                    levelDb: -80,
                    sampleRate: self.lastPublishedState.sampleRate,
                    updatedAt: now
                )
                self.publish(paused)
            } else if !self.lastPublishedState.isAudioPlaying && (now - self.lastPublishTime) >= 1.0 {
                // Keep-alive heartbeat while paused so Audio Sync stays green/orange in the main app.
                var heartbeat = self.lastPublishedState
                heartbeat.isBroadcastActive = true
                heartbeat.isAudioPlaying = false
                heartbeat.levelDb = -80
                heartbeat.updatedAt = now
                self.publish(heartbeat)
            }
        }
        timer.resume()
        silenceTimer = timer
    }

    private func stopSilenceWatchdog() {
        silenceTimer?.cancel()
        silenceTimer = nil
    }

    private func publish(_ state: SharedAudioState) {
        lastPublishedState = state
        lastPublishTime = state.updatedAt
        sender.send(state)
    }

    // MARK: - CMSampleBuffer PCM Extraction

    private func extractMonoFloatSamples(from sampleBuffer: CMSampleBuffer) -> (samples: [Float], sampleRate: Double)? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return nil
        }

        let asbd = asbdPtr.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM, asbd.mSampleRate > 0 else {
            return nil
        }

        let channels = max(1, Int(asbd.mChannelsPerFrame))
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isBigEndian = (asbd.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        var blockBuffer: CMBlockBuffer?
        var bufferListSize = 0

        // Query required AudioBufferList size first (handles multi-buffer non-interleaved layouts safely).
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &bufferListSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )

        guard bufferListSize > 0 else { return nil }

        let rawPtr = UnsafeMutableRawPointer.allocate(
            byteCount: bufferListSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPtr.deallocate() }

        let audioBufferListPtr = rawPtr.bindMemory(to: AudioBufferList.self, capacity: 1)
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: audioBufferListPtr,
            bufferListSize: bufferListSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )

        guard status == noErr else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferListPtr)
        guard let firstBuffer = buffers.first, let baseData = firstBuffer.mData else {
            return nil
        }

        let byteCount = Int(firstBuffer.mDataByteSize)
        guard byteCount > 0 else { return nil }

        if isFloat && asbd.mBitsPerChannel == 32 {
            let floatCount = byteCount / MemoryLayout<Float>.size
            let ptr = baseData.assumingMemoryBound(to: Float.self)
            if isNonInterleaved || channels == 1 {
                var mono = [Float](repeating: 0, count: floatCount)
                for i in 0..<floatCount {
                    mono[i] = ptr[i]
                }
                return (mono, asbd.mSampleRate)
            } else {
                let frameCount = floatCount / channels
                var mono = [Float](repeating: 0, count: frameCount)
                let invChannels = 1.0 / Float(channels)
                for f in 0..<frameCount {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += ptr[f * channels + c]
                    }
                    mono[f] = sum * invChannels
                }
                return (mono, asbd.mSampleRate)
            }
        }

        // ReplayKit `.audioApp` on iOS typically delivers 16-bit Big-Endian signed integer PCM.
        if !isFloat && asbd.mBitsPerChannel == 16 {
            let int16Count = byteCount / MemoryLayout<Int16>.size
            let ptr = baseData.assumingMemoryBound(to: UInt16.self)
            let scale: Float = 1.0 / 32_768.0

            if isNonInterleaved || channels == 1 {
                var mono = [Float](repeating: 0, count: int16Count)
                for i in 0..<int16Count {
                    let raw = isBigEndian ? CFSwapInt16BigToHost(ptr[i]) : ptr[i]
                    mono[i] = Float(Int16(bitPattern: raw)) * scale
                }
                return (mono, asbd.mSampleRate)
            } else {
                let frameCount = int16Count / channels
                var mono = [Float](repeating: 0, count: frameCount)
                let invChannels = scale / Float(channels)
                for f in 0..<frameCount {
                    var sum: Float = 0
                    for c in 0..<channels {
                        let raw = isBigEndian ? CFSwapInt16BigToHost(ptr[f * channels + c]) : ptr[f * channels + c]
                        sum += Float(Int16(bitPattern: raw))
                    }
                    mono[f] = sum * invChannels
                }
                return (mono, asbd.mSampleRate)
            }
        }

        return nil
    }
}
