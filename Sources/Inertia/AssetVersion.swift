import Vapor

/// Identifies the frontend assets required by a page.
public struct AssetVersion: Sendable, ExpressibleByStringLiteral {
    let resolve: @Sendable (Request) async throws -> String?

    public init(_ value: String) {
        self.resolve = { _ in value }
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public init(_ resolve: @escaping @Sendable (Request) async throws -> String?) {
        self.resolve = resolve
    }
}

private struct ResolvedVersion: StorageKey {
    let value: String?
    typealias Value = ResolvedVersion
}

extension InertiaRequest {
    func assetVersion() async throws -> String? {
        if let cached = request.storage[ResolvedVersion.self] { return cached.value }
        let version = try await request.application.inertia.assetVersion?.resolve(request)
        request.storage[ResolvedVersion.self] = ResolvedVersion(value: version)
        return version
    }
}
