import Darwin
import Foundation
import Network

/// Snapshot of system audio playback & tempo state sent from the ReplayKit Broadcast Extension
/// to the main PulseSync app over localhost UDP (`127.0.0.1`).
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

/// Ultra-lightweight POSIX UDP sender used inside the ReplayKit Broadcast Upload Extension.
/// Uses localhost (`127.0.0.1`) so no App Groups entitlement or paid Apple Developer account is needed.
public final class LocalAudioStateSender {
    private let sockFD: Int32
    private var addr: sockaddr_in
    private let encoder = JSONEncoder()

    public init(port: UInt16 = PulseSyncConstants.ipcPort) {
        self.sockFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        self.addr = address
    }

    deinit {
        if sockFD >= 0 {
            close(sockFD)
        }
    }

    public func send(_ state: SharedAudioState) {
        guard sockFD >= 0, let data = try? encoder.encode(state) else { return }
        var target = addr
        data.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            withUnsafePointer(to: &target) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockAddrPtr in
                    _ = sendto(
                        sockFD,
                        baseAddress,
                        data.count,
                        0,
                        sockAddrPtr,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
    }
}

/// Localhost UDP receiver used by the main PulseSync app to receive live tempo & playback state
/// from the ReplayKit Broadcast Upload Extension. Automatically restarts if iOS reclaims the socket.
public final class LocalAudioStateReceiver {
    private let queue = DispatchQueue(label: "com.pulsesync.ipc.receiver", qos: .userInteractive)
    private let decoder = JSONDecoder()
    private var listener: NWListener?
    private var isRunning = false
    private let port: UInt16
    private let onReceive: (SharedAudioState) -> Void

    public init(port: UInt16 = PulseSyncConstants.ipcPort, onReceive: @escaping (SharedAudioState) -> Void) {
        self.port = port
        self.onReceive = onReceive
    }

    public func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isRunning = true
            self.startListenerLocked()
        }
    }

    public func ensureListening() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            if self.listener == nil || self.listener?.state != .ready {
                self.startListenerLocked()
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isRunning = false
            self.listener?.cancel()
            self.listener = nil
        }
    }

    private func startListenerLocked() {
        listener?.cancel()
        listener = nil

        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        do {
            let newListener = try NWListener(using: params)
            newListener.stateUpdateHandler = { [weak self] state in
                guard let self, self.isRunning else { return }
                if case .failed = state {
                    self.queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        guard let self, self.isRunning else { return }
                        self.startListenerLocked()
                    }
                }
            }
            newListener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            newListener.start(queue: queue)
            listener = newListener
        } catch {
            queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.isRunning else { return }
                self.startListenerLocked()
            }
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveNext(on: connection)
    }

    private func receiveNext(on connection: NWConnection) {
        connection.receiveMessage { [weak self] content, _, _, error in
            guard let self else { return }
            if let data = content, let state = try? self.decoder.decode(SharedAudioState.self, from: data) {
                self.onReceive(state)
            }
            if error == nil {
                self.receiveNext(on: connection)
            } else {
                connection.cancel()
            }
        }
    }
}
