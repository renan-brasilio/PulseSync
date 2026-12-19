import CoreMIDI
import Foundation

/// Virtual CoreMIDI Clock transmitter that broadcasts standard MIDI Beat Clock (`0xF8` at 24 PPQN),
/// MIDI Start (`0xFA`), and MIDI Stop (`0xFC`) under the virtual source name `"PulseSync Clock"`.
///
/// "The Metronome by Soundbrenner" connects to `"PulseSync Clock"` via CoreMIDI Sync and
/// automatically starts, updates tempo, and pauses the paired Soundbrenner Pulse wearable.
public final class MIDIClockEngine {
    public static let pulsesPerQuarterNote: Double = 24.0

    private let queue = DispatchQueue(label: "com.pulsesync.midi.clock", qos: .userInteractive)
    private var clientRef = MIDIClientRef()
    private var virtualSourceRef = MIDIEndpointRef()
    private var isMIDISetup = false

    private var timer: DispatchSourceTimer?
    private var isRunning = false
    private var currentBPM: Double = 120.0
    private var pulseCounter: Int = 0

    /// Invoked on every quarter-note beat (every 24 MIDI clock pulses) for UI pulse animation.
    public var onBeat: (() -> Void)?

    public init() {
        setupMIDI()
    }

    deinit {
        stop()
        if virtualSourceRef != 0 {
            MIDIEndpointDispose(virtualSourceRef)
        }
        if clientRef != 0 {
            MIDIClientDispose(clientRef)
        }
    }

    public var isReady: Bool {
        isMIDISetup
    }

    private func setupMIDI() {
        let clientStatus = MIDIClientCreateWithBlock("PulseSync" as CFString, &clientRef, nil)
        guard clientStatus == noErr else { return }

        let sourceStatus = MIDISourceCreateWithProtocol(
            clientRef,
            PulseSyncConstants.midiSourceName as CFString,
            ._1_0,
            &virtualSourceRef
        )
        isMIDISetup = (sourceStatus == noErr)
    }

    /// Starts sending MIDI Start (`0xFA`) followed by continuous 24-PPQN MIDI Clock (`0xF8`) pulses.
    public func start(bpm: Double) {
        queue.async { [weak self] in
            guard let self else { return }
            let clamped = Self.clampBPM(bpm)
            self.currentBPM = clamped

            if self.isRunning {
                self.rescheduleTimer(bpm: clamped)
                return
            }

            self.isRunning = true
            self.pulseCounter = 0
            self.sendSystemRealtime(0xFA) // MIDI Start
            self.rescheduleTimer(bpm: clamped)
        }
    }

    /// Updates tempo seamlessly without interrupting MIDI playback.
    public func setBPM(_ bpm: Double) {
        queue.async { [weak self] in
            guard let self else { return }
            let clamped = Self.clampBPM(bpm)
            guard abs(clamped - self.currentBPM) >= 0.1 else { return }
            self.currentBPM = clamped
            if self.isRunning {
                self.rescheduleTimer(bpm: clamped)
            }
        }
    }

    /// Stops the MIDI clock timer and transmits MIDI Stop (`0xFC`).
    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.timer?.cancel()
            self.timer = nil
            guard self.isRunning else { return }
            self.isRunning = false
            self.sendSystemRealtime(0xFC) // MIDI Stop
        }
    }

    // MARK: - Private Scheduling & UMP Transmission

    private func rescheduleTimer(bpm: Double) {
        timer?.cancel()
        let intervalSeconds = 60.0 / (bpm * Self.pulsesPerQuarterNote)
        let intervalNs = UInt64((intervalSeconds * 1_000_000_000.0).rounded())

        let newTimer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        newTimer.schedule(
            deadline: .now(),
            repeating: .nanoseconds(Int(intervalNs)),
            leeway: .nanoseconds(500_000) // 0.5 ms tight timing leeway
        )
        newTimer.setEventHandler { [weak self] in
            guard let self, self.isRunning else { return }
            self.sendSystemRealtime(0xF8) // MIDI Clock tick
            if self.pulseCounter % 24 == 0 {
                self.onBeat?()
            }
            self.pulseCounter = (self.pulseCounter + 1) % 24
        }
        newTimer.resume()
        timer = newTimer
    }

    private func sendSystemRealtime(_ statusByte: UInt8) {
        guard isMIDISetup, virtualSourceRef != 0 else { return }

        // MIDI 1.0 Universal MIDI Packet (UMP) System Real-Time message:
        // Message Type 0x1 (System Common / Real-Time), Group 0x0, Status byte in bits 23..16.
        let umpWord: UInt32 = 0x1000_0000 | (UInt32(statusByte) << 16)
        var eventList = MIDIEventList()
        let packet = MIDIEventListInit(&eventList, ._1_0)
        var word = umpWord
        MIDIEventListAdd(&eventList, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
        MIDIReceivedEventList(virtualSourceRef, &eventList)
    }

    private static func clampBPM(_ bpm: Double) -> Double {
        min(max(bpm, 30.0), 300.0)
    }
}
