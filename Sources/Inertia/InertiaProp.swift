import Vapor

public protocol InertiaProp: Sendable {
    func resolve(on request: Request) async throws -> any Encodable & Sendable
}

public struct ValueProp<Value: Encodable & Sendable>: InertiaProp {
    let value: Value

    public func resolve(on request: Request) async throws -> any Encodable & Sendable {
        value
    }
}

extension InertiaProp {
    public static func value<T: Encodable & Sendable>(_ value: T) -> Self where Self == ValueProp<T> {
        ValueProp(value: value)
    }
}

public typealias InertiaPropLoader = @Sendable (Request) async throws -> any Encodable & Sendable

public struct LazyProp: InertiaProp {
    let load: InertiaPropLoader
    public func resolve(on request: Request) async throws -> any Encodable & Sendable { try await load(request) }
}

public struct AlwaysProp: InertiaProp {
    let load: InertiaPropLoader
    public func resolve(on request: Request) async throws -> any Encodable & Sendable { try await load(request) }
}

public struct OptionalProp: InertiaProp {
    let load: InertiaPropLoader
    public func resolve(on request: Request) async throws -> any Encodable & Sendable { try await load(request) }
}

extension InertiaProp {
    public static func lazy(_ load: @escaping InertiaPropLoader) -> Self where Self == LazyProp {
        LazyProp(load: load)
    }

    public static func always(_ load: @escaping InertiaPropLoader) -> Self where Self == AlwaysProp {
        AlwaysProp(load: load)
    }

    public static func optional(_ load: @escaping InertiaPropLoader) -> Self where Self == OptionalProp {
        OptionalProp(load: load)
    }

    public static func lazy(_ load: @escaping @Sendable () async throws -> any Encodable & Sendable) -> Self where Self == LazyProp {
        .lazy { _ in try await load() }
    }

    public static func always(_ load: @escaping @Sendable () async throws -> any Encodable & Sendable) -> Self where Self == AlwaysProp {
        .always { _ in try await load() }
    }

    public static func optional(_ load: @escaping @Sendable () async throws -> any Encodable & Sendable) -> Self where Self == OptionalProp {
        .optional { _ in try await load() }
    }
}

public struct ObjectProp: InertiaProp {
    let children: InertiaProps

    public func resolve(on request: Request) async throws -> any Encodable & Sendable {
        let resolver = PropResolver(request: request, component: nil, encoder: request.application.inertia.jsonEncoder)
        var metadata = PropMetadata()
        return try await resolver.resolve(children, metadata: &metadata)
    }
}

extension InertiaProp {
    public static func object(_ children: InertiaProps) -> Self where Self == ObjectProp {
        ObjectProp(children: children)
    }
}
