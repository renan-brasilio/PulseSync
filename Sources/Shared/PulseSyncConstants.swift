import Foundation

public enum PulseSyncConstants {
    /// Shared App Group identifier used by both the main app and ReplayKit Broadcast Extension.
    /// Update this in both `.entitlements` files if you change your bundle ID prefix in Xcode.
    public static let appGroupIdentifier = "group.com.pulsesync.shared"

    /// Bundle identifier of the ReplayKit Broadcast Upload Extension.
    public static let broadcastExtensionBundleID = "com.pulsesync.app.broadcast"

    /// Virtual CoreMIDI source name visible inside "The Metronome by Soundbrenner".
    public static let midiSourceName = "PulseSync Clock"

    /// Darwin notification posted whenever the broadcast extension updates playback/tempo state.
    public static let stateChangedNotification = "com.pulsesync.shared.stateChanged"

    /// Darwin notification posted when the broadcast session starts or ends.
    public static let broadcastStatusNotification = "com.pulsesync.shared.broadcastStatus"

    /// UserDefaults keys inside the App Group container.
    public static let audioStateKey = "pulsesync.audioState"
}
