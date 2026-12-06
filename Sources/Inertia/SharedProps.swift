import Vapor

public typealias InertiaProps = [String: any InertiaProp]
public typealias InertiaShare = @Sendable (Request) async throws -> InertiaProps

extension InertiaConfiguration {
    public mutating func share(_ props: InertiaProps) {
        share { _ in props }
    }

    public mutating func share(_ provider: @escaping InertiaShare) {
        shares.append(provider)
    }
}

private struct RequestShares: StorageKey, LockKey {
    typealias Value = RequestShares
    var groups: [InertiaShare] = []
    var handler: [InertiaShare] = []
}

extension InertiaRequest {
    public func share(_ props: InertiaProps) {
        share { _ in props }
    }

    public func share(_ provider: @escaping InertiaShare) {
        register(provider, at: \.handler)
    }

    fileprivate func register(_ provider: @escaping InertiaShare, at key: WritableKeyPath<RequestShares, [InertiaShare]>) {
        request.application.locks.lock(for: RequestShares.self).withLock {
            var shares = request.storage[RequestShares.self] ?? RequestShares()
            shares[keyPath: key].append(provider)
            request.storage[RequestShares.self] = shares
        }
    }

    func sharedPropLayers(configuration: InertiaConfiguration) async throws -> [InertiaProps] {
        let scoped = request.storage[RequestShares.self] ?? RequestShares()
        var layers: [InertiaProps] = []
        for provider in configuration.shares + scoped.groups + scoped.handler {
            layers.append(try await provider(request))
        }
        return layers
    }
}

public struct InertiaShareMiddleware: AsyncMiddleware {
    private let provider: InertiaShare

    public init(_ props: InertiaProps) { self.init { _ in props } }

    public init(_ provider: @escaping InertiaShare) { self.provider = provider }

    public func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        request.inertia.register(provider, at: \.groups)
        return try await next.respond(to: request)
    }
}
