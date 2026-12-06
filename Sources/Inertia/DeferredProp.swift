import Vapor

public struct DeferredProp: InertiaProp {
    enum Rescue: Sendable {
        case fallback(@Sendable (any Error) async throws -> any Encodable & Sendable)
        case omit
    }

    let load: InertiaPropLoader
    var rescueStrategy: Rescue?
    var groupName = "default"

    public func group(_ name: String) -> Self {
        var prop = self
        prop.groupName = name
        return prop
    }

    /// Supply a replacement value when the deferred loader throws.
    public func rescue(_ fallback: @escaping @Sendable (any Error) async throws -> any Encodable & Sendable) -> Self {
        var prop = self
        prop.rescueStrategy = .fallback(fallback)
        return prop
    }

    /// Omit a failed prop and mark its path for the Inertia client's rescue slot.
    public func rescue() -> Self {
        var prop = self
        prop.rescueStrategy = .omit
        return prop
    }

    public func resolve(on request: Request) async throws -> any Encodable & Sendable {
        do {
            return try await load(request)
        } catch {
            guard case .fallback(let fallback) = rescueStrategy else { throw error }
            return try await fallback(error)
        }
    }
}

extension InertiaProp {
    public static func `defer`(_ load: @escaping InertiaPropLoader) -> Self where Self == DeferredProp {
        DeferredProp(load: load)
    }

    public static func `defer`(_ load: @escaping @Sendable () async throws -> any Encodable & Sendable) -> Self where Self == DeferredProp {
        .defer { _ in try await load() }
    }
}
