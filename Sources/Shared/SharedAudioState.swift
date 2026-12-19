import Foundation

/// Snapshot of system audio playback & tempo state passed from the ReplayKit Broadcast Extension
/// to the main PulseSync app over the shared App Group container.
public struct SharedAudioState: Codable, Equatable, Sendable {
    public var isBroadcastActive: Bool
    public var isAudioPlaying: Bool
    public var detectedBPM: Double
    public var confidence: Double
    public var levelDb: Float
    public var sampleRate: Double
    public var updatedAt: TimeInterval

    public init(
        isBroadcastActive: Bool = false,
        isAudioPlaying: Bool = false,
        detectedBPM: Double = 0,
        confidence: Double = 0,
        levelDb: Float = -80,
        sampleRate: Double = 44_100,
        updatedAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.isBroadcastActive = isBroadcastActive
        self.isAudioPlaying = isAudioPlaying
        self.detectedBPM = detectedBPM
        self.confidence = confidence
        self.levelDb = levelDb
        self.sampleRate = sampleRate
        self.updatedAt = updatedAt
    }

    public static let idle = SharedAudioState()
}

/// Lightweight cross-process persistence using App Group `UserDefaults`.
public final class AppGroupStore {
    private let defaults: UserDefaults?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(suiteName: String = PulseSyncConstants.appGroupIdentifier) {
        self.defaults = UserDefaults(suiteName: suiteName)
    }

    public func write(_ state: SharedAudioState) {
        guard let data = try? encoder.encode(state) else { return }
        defaults?.set(data, forKey: PulseSyncConstants.audioStateKey)
    }

    public func read() -> SharedAudioState {
        guard
            let data = defaults?.data(forKey: PulseSyncConstants.audioStateKey),
            let state = try? decoder.decode(SharedAudioState.self, from: data)
        else {
            return .idle
        }
        return state
    }
}

/// Thin wrapper over `CFNotificationCenterGetDarwinNotifyCenter` for low-latency IPC
/// between the ReplayKit Broadcast Upload Extension and the main iOS app.
public final class DarwinNotificationBridge {
    public static let shared = DarwinNotificationBridge()

    private let lock = NSLock()
    private var handlers: [String: () -> Void] = [:]

    private init() {}

    public func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    public func observe(_ name: String, handler: @escaping () -> Void) {
        lock.lock()
        let alreadyRegistered = handlers[name] != nil
        handlers[name] = handler
        lock.unlock()

        guard !alreadyRegistered else { return }

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, observer, cfName, _, _ in
                guard let observer, let cfName else { return }
                let bridge = Unmanaged<DarwinNotificationBridge>.fromOpaque(observer).takeUnretainedValue()
                let key = cfName.rawValue as String
                bridge.dispatch(key)
            },
            name as CFString,
            nil,
            .deliverImmediately
        )
    }

    public func removeObserver(_ name: String) {
        lock.lock()
        handlers.removeValue(forKey: name)
        lock.unlock()

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterRemoveObserver(
            center,
            observer,
            CFNotificationName(name as CFString),
            nil
        )
    }

    private func dispatch(_ name: String) {
        lock.lock()
        let handler = handlers[name]
        lock.unlock()
        handler?()
    }
}
