import Vapor

/// The client retains this prop by cache key across Inertia visits.
public struct OnceProp: InertiaProp {
    let base: any InertiaProp
    var key: String?
    var expiration: Date?
    var forceRefresh = false

    public func `as`(_ key: String) -> Self {
        var prop = self
        prop.key = key
        return prop
    }

    public func until(_ expiration: Date) -> Self {
        var prop = self
        prop.expiration = expiration
        return prop
    }

    public func fresh(_ enabled: Bool = true) -> Self {
        var prop = self
        prop.forceRefresh = enabled
        return prop
    }

    public func resolve(on request: Request) async throws -> any Encodable & Sendable {
        try await base.resolve(on: request)
    }
}

extension InertiaProp {
    public static func once(_ load: @escaping InertiaPropLoader) -> Self where Self == OnceProp {
        OnceProp(base: LazyProp(load: load))
    }

    public static func once(_ load: @escaping @Sendable () async throws -> any Encodable & Sendable) -> Self where Self == OnceProp {
        .once { _ in try await load() }
    }
}

/// Prop types whose initial loading behavior can be combined with client caching.
public protocol OnceableProp: InertiaProp {}

extension OnceableProp {
    public func once(as key: String? = nil, until expiration: Date? = nil) -> OnceProp {
        OnceProp(base: self, key: key, expiration: expiration)
    }
}

extension DeferredProp: OnceableProp {}
extension OptionalProp: OnceableProp {}
