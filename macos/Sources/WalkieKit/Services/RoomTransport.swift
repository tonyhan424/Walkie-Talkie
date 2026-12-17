import Foundation

public enum TransportState: Equatable, Sendable {
    case idle
    case connecting
    case connected
    /// Lost the connection; `retryIn` is set when a reconnect is scheduled.
    case disconnected(reason: String?, retryIn: TimeInterval?)
}

public enum TransportEvent: Sendable, Equatable {
    case stateChanged(TransportState)
    case received(ServerEvent)
}

/// The only way the app talks to the network. The UI and `RoomSession` never
/// see sockets, so the WebSocket client can be replaced (e.g. by a WebRTC data
/// channel or an in-process mock) without touching them.
@MainActor
public protocol RoomTransport: AnyObject {
    /// Delivered on the main actor.
    var onEvent: ((TransportEvent) -> Void)? { get set }
    var state: TransportState { get }
    /// Connect (and keep reconnecting) until `disconnect()` is called.
    func connect()
    func disconnect()
    /// Fire-and-forget. Events sent while disconnected are dropped.
    func send(_ event: ClientEvent)
}
