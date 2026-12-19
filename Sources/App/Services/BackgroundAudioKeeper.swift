import AVFoundation
import Foundation

/// Keeps the PulseSync app alive in the background so CoreMIDI Clock continues transmitting
/// to "The Metronome by Soundbrenner" while the user is in Spotify or YouTube.
///
/// Uses `.playback` with `.mixWithOthers` and outputs pure silence (zeros), so it never
/// interrupts, pauses, or ducks other audio apps.
public final class BackgroundAudioKeeper {
    private let engine = AVAudioEngine()
    private var silenceNode: AVAudioSourceNode?
    public private(set) var isActive: Bool = false

    public init() {}

    public func start() {
        guard !isActive else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
            let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
                for buffer in buffers {
                    if let data = buffer.mData {
                        memset(data, 0, Int(buffer.mDataByteSize))
                    }
                }
                return noErr
            }

            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.0
            try engine.start()

            silenceNode = node
            isActive = true
        } catch {
            isActive = false
        }
    }

    public func stop() {
        guard isActive else { return }
        engine.stop()
        if let node = silenceNode {
            engine.detach(node)
            silenceNode = nil
        }
        isActive = false
    }
}
