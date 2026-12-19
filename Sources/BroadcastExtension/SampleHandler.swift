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
    private let store = AppGroupStore()
    private let activityDetector = AudioActivityDetector()
    private let tempoEstimator = TempoEstimator()

    private var lastPublishedState = SharedAudioState.idle
    private var lastPublishTime: TimeInterval = 0
    private var lastKnownBPM: Double = 0
    private var lastConfidence: Double = 0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        activityDetector.reset()
        tempoEstimator.reset()
        lastKnownBPM = 0
        lastConfidence = 0

        let initial = SharedAudioState(
            isBroadcastActive: true,
            isAudioPlaying: false,
            detectedBPM: 0,
            confidence: 0,
            levelDb: -80,
            sampleRate: 44_100,
            updatedAt: Date().timeIntervalSince1970
        )
        publish(initial, force: true)
        DarwinNotificationBridge.shared.post(PulseSyncConstants.broadcastStatusNotification)
    }

    override func broadcastPaused() {
        activityDetector.reset()
        tempoEstimator.reset()
        let paused = SharedAudioState(
            isBroadcastActive: true,
            isAudioPlaying: false,
            detectedBPM: lastKnownBPM,
            confidence: 0,
            levelDb: -80,
            sampleRate: lastPublishedState.sampleRate,
            updatedAt: Date().timeIntervalSince1970
        )
        publish(paused, force: true)
    }

    override func broadcastResumed() {
        activityDetector.reset()
        tempoEstimator.reset()
    }

    override func broadcastFinished() {
        activityDetector.reset()
        tempoEstimator.reset()
        publish(.idle, force: true)
        DarwinNotificationBridge.shared.post(PulseSyncConstants.broadcastStatusNotification)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        // Only inspect internal app audio; skip video & microphone frames immediately to keep RAM tiny.
        guard sampleBufferType == .audioApp else { return }
        guard let extracted = extractMonoFloatSamples(from: sampleBuffer) else { return }

        let activity = activityDetector.process(samples: extracted.samples, sampleRate: extracted.sampleRate)

        var didBPMChange = false
        if activity.isPlaying {
            if let estimate = tempoEstimator.process(samples: extracted.samples, sampleRate: extracted.sampleRate) {
                if abs(estimate.bpm - lastKnownBPM) >= 0.5 || abs(estimate.confidence - lastConfidence) >= 0.15 {
                    lastKnownBPM = estimate.bpm
                    lastConfidence = estimate.confidence
                    didBPMChange = true
                }
            }
        } else if activity.didStateChange {
            // Reset tempo history on pause so the next song locks onto its tempo quickly.
            tempoEstimator.reset()
            lastConfidence = 0
        }

        let now = Date().timeIntervalSince1970
        let shouldThrottlePublish = (now - lastPublishTime) >= 0.12 // ~8 Hz meter updates

        if activity.didStateChange || didBPMChange || shouldThrottlePublish {
            let state = SharedAudioState(
                isBroadcastActive: true,
                isAudioPlaying: activity.isPlaying,
                detectedBPM: lastKnownBPM,
                confidence: lastConfidence,
                levelDb: activity.levelDb,
                sampleRate: extracted.sampleRate,
                updatedAt: now
            )
            publish(state, force: activity.didStateChange || didBPMChange)
        }
    }

    private func publish(_ state: SharedAudioState, force: Bool) {
        lastPublishedState = state
        lastPublishTime = state.updatedAt
        store.write(state)
        if force {
            DarwinNotificationBridge.shared.post(PulseSyncConstants.stateChangedNotification)
        }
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
