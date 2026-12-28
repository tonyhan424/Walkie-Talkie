import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// v1 `RoomTransport`: URLSessionWebSocketTask with heartbeats and
/// exponential-backoff reconnects.
@MainActor
public final class WebSocketRoomTransport: RoomTransport {
    public var onEvent: ((TransportEvent) -> Void)?
    public private(set) var state: TransportState = .idle {
        didSet { if state != oldValue { onEvent?(.stateChanged(state)) } }
    }

    private let urlProvider: () -> URL?
    private let heartbeatInterval: TimeInterval
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var wantsConnection = false
    private var attempt = 0
    /// Bumped on every (re)connect so callbacks from stale sockets are ignored.
    private var generation = 0

    public init(url: @escaping () -> URL?, heartbeatInterval: TimeInterval = AppConstants.heartbeatInterval) {
        self.urlProvider = url
        self.heartbeatInterval = heartbeatInterval
        self.session = URLSession(configuration: .default)
    }

    public func connect() {
        wantsConnection = true
        if case .connected = state { return }
        if case .connecting = state { return }
        open()
    }

    public func disconnect() {
        wantsConnection = false
        teardown()
        state = .idle
    }

    public func send(_ event: ClientEvent) {
        guard state == .connected, let task else { return }
        guard let data = try? event.encoded(), let json = String(data: data, encoding: .utf8) else { return }
        // Called directly, not from a Task, so quick messages leave in the order they were written.
        // Failures surface through the receive loop, which triggers a reconnect.
        task.send(.string(json)) { _ in }
    }

    // MARK: - Lifecycle

    private func open() {
        teardown()
        guard let url = urlProvider() else {
            state = .disconnected(reason: "Invalid server URL", retryIn: nil)
            return
        }
        generation += 1
        let gen = generation
        state = .connecting
        let task = session.webSocketTask(with: url)
        // Joining a room delivers every open thread at once. Going over this drops the connection.
        task.maximumMessageSize = 4 * 1024 * 1024
        self.task = task
        task.resume()

        // A successful ping is our "socket is open" signal.
        task.sendPing { [weak self] error in
            Task { @MainActor in
                guard let self, gen == self.generation else { return }
                if let error { self.fail(gen, error) } else { self.didOpen(gen) }
            }
        }
        receiveTask = Task { [weak self] in await self?.receiveLoop(task, gen) }
    }

    private func didOpen(_ gen: Int) {
        attempt = 0
        state = .connected
        heartbeatTask = Task { [weak self, heartbeatInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(heartbeatInterval))
                guard let self, gen == self.generation, !Task.isCancelled else { return }
                self.send(.heartbeat)
            }
        }
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask, _ gen: Int) async {
        while gen == generation {
            do {
                let message = try await task.receive()
                guard gen == generation else { return }
                let data: Data?
                switch message {
                case .string(let s): data = s.data(using: .utf8)
                case .data(let d): data = d
                @unknown default: data = nil
                }
                guard let data else { continue }
                do {
                    onEvent?(.received(try ServerEvent.decode(data)))
                } catch {
                    #if DEBUG
                    print("[transport] undecodable frame: \(error)")
                    #endif
                }
            } catch {
                fail(gen, error)
                return
            }
        }
    }

    private func fail(_ gen: Int, _ error: Error) {
        guard gen == generation else { return }
        teardown()
        guard wantsConnection else {
            state = .idle
            return
        }
        attempt += 1
        let delay = min(30, 0.5 * pow(2, Double(min(attempt, 6)))) + Double.random(in: 0...0.4)
        state = .disconnected(reason: error.localizedDescription, retryIn: delay)
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, self.wantsConnection else { return }
            self.open()
        }
    }

    private func teardown() {
        generation += 1
        heartbeatTask?.cancel()
        receiveTask?.cancel()
        reconnectTask?.cancel()
        heartbeatTask = nil
        receiveTask = nil
        reconnectTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }
}
