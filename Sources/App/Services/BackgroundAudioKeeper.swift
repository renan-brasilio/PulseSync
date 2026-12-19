import AVFoundation
import Foundation
import UIKit

/// Keeps the PulseSync app alive in the background so Ableton Link & CoreMIDI stay connected
/// while the user switches between Spotify, YouTube, Soundbrenner, etc.
///
/// Self-heals automatically after iOS audio interruptions (e.g. YouTube, phone calls, route changes)
/// so background sync never silently dies.
public final class BackgroundAudioKeeper {
    private let engine = AVAudioEngine()
    private var silenceNode: AVAudioSourceNode?
    private var shouldBeActive: Bool = false
    private var observers: [NSObjectProtocol] = []

    public var isActive: Bool {
        shouldBeActive && engine.isRunning
    }

    public init() {
        registerObservers()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        stop()
    }

    public func start() {
        shouldBeActive = true
        ensureRunning()
    }

    public func stop() {
        shouldBeActive = false
        if engine.isRunning {
            engine.stop()
        }
        if let node = silenceNode {
            engine.detach(node)
            silenceNode = nil
        }
    }

    /// Re-activates the silent audio session and restarts `AVAudioEngine` if iOS interrupted it.
    public func ensureRunning() {
        guard shouldBeActive else { return }
        if engine.isRunning { return }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            if silenceNode == nil {
                let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
                let node = AVAudioSourceNode(format: format) { _, _, _, audioBufferList -> OSStatus in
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
                silenceNode = node
            }

            engine.mainMixerNode.outputVolume = 0.0
            engine.prepare()
            try engine.start()
        } catch {
            // Will retry on next interruption end / foreground / watchdog tick.
        }
    }

    private func registerObservers() {
        let nc = NotificationCenter.default

        observers.append(nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, self.shouldBeActive else { return }
            guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
                return
            }
            if type == .ended {
                self.ensureRunning()
            }
        })

        observers.append(nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.ensureRunning()
        })

        observers.append(nc.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.ensureRunning()
        })

        observers.append(nc.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.ensureRunning()
        })
    }
}
