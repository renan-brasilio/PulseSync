import Foundation

public enum PulseSyncConstants {
    /// Bundle identifier of the ReplayKit Broadcast Upload Extension.
    public static let broadcastExtensionBundleID = "com.renanbrasilio.pulsesync.broadcast"

    /// Virtual CoreMIDI source name visible inside "The Metronome by Soundbrenner".
    public static let midiSourceName = "PulseSync Clock"

    /// Localhost UDP port used for zero-entitlement IPC between the Broadcast Extension and main app.
    /// Works on free Apple Personal Teams (no App Groups capability required).
    public static let ipcPort: UInt16 = 48_291
}
