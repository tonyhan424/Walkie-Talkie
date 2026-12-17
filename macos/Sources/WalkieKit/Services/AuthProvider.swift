import Foundation

/// Produces credentials for `join_room`. v1 is anonymous; a v2 Google provider
/// returns a verified token and the session engine does not change.
@MainActor
public protocol AuthProvider: AnyObject {
    var providerID: String { get }
    func credentials(displayName: String) async throws -> AuthCredentials
}

/// Anonymous display-name session with a random, device-scoped user id so
/// reconnects keep the same identity.
@MainActor
public final class AnonymousAuthProvider: AuthProvider {
    public let providerID = "anonymous"
    private let defaults: UserDefaults
    private static let key = "walkie.anonymousUserId"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var deviceUserId: UserID {
        if let existing = defaults.string(forKey: Self.key) { return existing }
        let id = "usr_" + Self.randomToken(length: 22)
        defaults.set(id, forKey: Self.key)
        return id
    }

    public func credentials(displayName: String) async throws -> AuthCredentials {
        AuthCredentials(provider: providerID, userId: deviceUserId, displayName: displayName)
    }

    static func randomToken(length: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet[Int(rng.next(upperBound: UInt64(alphabet.count)))] })
    }
}
