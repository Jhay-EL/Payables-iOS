//
//  WatchSimulatorBridge.swift
//  PayablesWatchShared
//
//  Simulator-only (`#if targetEnvironment(simulator)`) localhost fallback bridge
//  using Network.framework (`127.0.0.1`) so paired iOS + watchOS Simulators can
//  test the exact same `WatchSnapshot` and `WatchMutationCommand` sync flows
//  even on Simulator runtimes where `wcd` / `com.apple.appconduitd` is unavailable.
//  Completely compiled out of physical device builds.
//

#if targetEnvironment(simulator)
import Foundation
import Network

public nonisolated struct WatchSimulatorEnvelope: Codable, Sendable {
    public var requestSnapshot: Bool?
    public var snapshotData: Data?
    public var commandData: Data?
    public var iconPayloads: [String: Data]?
    public var ping: Bool?
    public var pong: Bool?

    public init(
        requestSnapshot: Bool? = nil,
        snapshotData: Data? = nil,
        commandData: Data? = nil,
        iconPayloads: [String: Data]? = nil,
        ping: Bool? = nil,
        pong: Bool? = nil
    ) {
        self.requestSnapshot = requestSnapshot
        self.snapshotData = snapshotData
        self.commandData = commandData
        self.iconPayloads = iconPayloads
        self.ping = ping
        self.pong = pong
    }
}

public nonisolated enum WatchSimulatorBridgeConfig {
    /// iPhone simulator listener port (Watch -> iPhone snapshot requests & mutations).
    public static let port: UInt16 = 49_173
    /// Watch simulator listener port (iPhone -> Watch live pushes & presence pings).
    public static let watchPort: UInt16 = 49_174
}

// MARK: - Shared Framed Loopback Server & Client

public nonisolated final class WatchSimulatorFramedServer: @unchecked Sendable {
    private let queue: DispatchQueue
    private let portValue: UInt16
    private var listener: NWListener?
    private let onRequest: @Sendable (WatchSimulatorEnvelope, @escaping @Sendable (WatchSimulatorEnvelope) -> Void) -> Void

    public init(
        port: UInt16,
        queueLabel: String,
        onRequest: @escaping @Sendable (WatchSimulatorEnvelope, @escaping @Sendable (WatchSimulatorEnvelope) -> Void) -> Void
    ) {
        self.portValue = port
        self.queue = DispatchQueue(label: queueLabel)
        self.onRequest = onRequest
    }

    public func start() {
        queue.async { [weak self] in
            guard let self, self.listener == nil else { return }
            guard let port = NWEndpoint.Port(rawValue: self.portValue) else { return }

            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)

            do {
                let listener = try NWListener(using: params)
                listener.newConnectionHandler = { [weak self] connection in
                    self?.handleConnection(connection)
                }
                listener.stateUpdateHandler = { [weak self] state in
                    if case .failed = state {
                        self?.listener?.cancel()
                        self?.listener = nil
                    }
                }
                listener.start(queue: self.queue)
                self.listener = listener
            } catch {
                self.listener = nil
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
        }
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveFramedData(on: connection) { [weak self] payloadData in
            guard let self,
                  let payloadData,
                  let request = try? JSONDecoder().decode(WatchSimulatorEnvelope.self, from: payloadData) else {
                connection.cancel()
                return
            }

            self.onRequest(request) { response in
                guard let responseData = try? JSONEncoder().encode(response) else {
                    connection.cancel()
                    return
                }
                sendFramedData(responseData, on: connection) {
                    connection.cancel()
                }
            }
        }
    }
}

private nonisolated enum WatchSimulatorFramedClient {
    static func send(
        _ envelope: WatchSimulatorEnvelope,
        toPort portValue: UInt16,
        queue: DispatchQueue,
        timeoutSeconds: Double,
        completion: @escaping @Sendable (WatchSimulatorEnvelope?) -> Void
    ) {
        guard let port = NWEndpoint.Port(rawValue: portValue),
              let encoded = try? JSONEncoder().encode(envelope) else {
            completion(nil)
            return
        }

        let connection = NWConnection(
            host: .ipv4(.loopback),
            port: port,
            using: .tcp
        )

        final class OnceGate: @unchecked Sendable {
            private let lock = NSLock()
            private var fired = false
            func tryFire() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                guard !fired else { return false }
                fired = true
                return true
            }
        }

        let gate = OnceGate()
        let finish: @Sendable (WatchSimulatorEnvelope?) -> Void = { result in
            guard gate.tryFire() else { return }
            connection.cancel()
            completion(result)
        }

        queue.asyncAfter(deadline: .now() + timeoutSeconds) {
            finish(nil)
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                sendFramedData(encoded, on: connection) {
                    receiveFramedData(on: connection) { responseData in
                        if let responseData,
                           let decoded = try? JSONDecoder().decode(WatchSimulatorEnvelope.self, from: responseData) {
                            finish(decoded)
                        } else {
                            finish(nil)
                        }
                    }
                }
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }

        connection.start(queue: queue)
    }
}

// MARK: - iPhone Simulator Server & Watch Push Client

#if os(iOS)
public nonisolated final class WatchSimulatorBridgeServer: @unchecked Sendable {
    private let server: WatchSimulatorFramedServer

    public init(
        onRequest: @escaping @Sendable (WatchSimulatorEnvelope, @escaping @Sendable (WatchSimulatorEnvelope) -> Void) -> Void
    ) {
        self.server = WatchSimulatorFramedServer(
            port: WatchSimulatorBridgeConfig.port,
            queueLabel: "jhay.el.Payables.watchSimServer",
            onRequest: onRequest
        )
    }

    public func start() { server.start() }
    public func stop() { server.stop() }
}

public nonisolated enum WatchSimulatorPhoneClient {
    private static let queue = DispatchQueue(label: "jhay.el.Payables.watchSimPhoneClient")

    public static func send(
        _ envelope: WatchSimulatorEnvelope,
        timeoutSeconds: Double = 1.2,
        completion: @escaping @Sendable (WatchSimulatorEnvelope?) -> Void
    ) {
        WatchSimulatorFramedClient.send(
            envelope,
            toPort: WatchSimulatorBridgeConfig.watchPort,
            queue: queue,
            timeoutSeconds: timeoutSeconds,
            completion: completion
        )
    }
}
#endif

// MARK: - Watch Simulator Client & Push Listener

#if os(watchOS)
public nonisolated enum WatchSimulatorBridgeClient {
    private static let queue = DispatchQueue(label: "jhay.el.Payables.watchSimClient")

    public static func send(
        _ envelope: WatchSimulatorEnvelope,
        timeoutSeconds: Double = 3.0,
        completion: @escaping @Sendable (WatchSimulatorEnvelope?) -> Void
    ) {
        WatchSimulatorFramedClient.send(
            envelope,
            toPort: WatchSimulatorBridgeConfig.port,
            queue: queue,
            timeoutSeconds: timeoutSeconds,
            completion: completion
        )
    }
}

public nonisolated final class WatchSimulatorWatchServer: @unchecked Sendable {
    private let server: WatchSimulatorFramedServer

    public init(
        onRequest: @escaping @Sendable (WatchSimulatorEnvelope, @escaping @Sendable (WatchSimulatorEnvelope) -> Void) -> Void
    ) {
        self.server = WatchSimulatorFramedServer(
            port: WatchSimulatorBridgeConfig.watchPort,
            queueLabel: "jhay.el.Payables.watchSimPushListener",
            onRequest: onRequest
        )
    }

    public func start() { server.start() }
    public func stop() { server.stop() }
}
#endif

// MARK: - Length-Prefixed Framing Helpers

private nonisolated func sendFramedData(
    _ data: Data,
    on connection: NWConnection,
    completion: @escaping @Sendable () -> Void
) {
    var length = UInt32(data.count).bigEndian
    var framed = Data(bytes: &length, count: 4)
    framed.append(data)
    connection.send(content: framed, completion: .contentProcessed { _ in
        completion()
    })
}

private nonisolated func receiveFramedData(
    on connection: NWConnection,
    completion: @escaping @Sendable (Data?) -> Void
) {
    connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { headerData, _, _, error in
        guard error == nil, let headerData, headerData.count == 4 else {
            completion(nil)
            return
        }
        let length = headerData.withUnsafeBytes { ptr -> Int in
            Int(UInt32(bigEndian: ptr.load(as: UInt32.self)))
        }
        guard length > 0 && length <= 2_097_152 else {
            completion(nil)
            return
        }
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { bodyData, _, _, bodyError in
            guard bodyError == nil, let bodyData, bodyData.count == length else {
                completion(nil)
                return
            }
            completion(bodyData)
        }
    }
}
#endif
