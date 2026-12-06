import Vapor

public struct InertiaConfiguration: Sendable {
    public var onError: InertiaMiddleware.ErrorHandler?

    public var captureValidationsError = true

    public var flashStore: any InertiaFlashStore = InertiaSessionFlashStore()

    /// Configure optional client metadata before serializing the page for JSON, HTML, or SSR.
    public var configurePage: (@Sendable (inout InertiaPage, Request) -> Void)?

    public var encryptHistory = false

    public var redirectBackFallback = "/"

    public var assetVersion: AssetVersion?
    let viteManifests = ViteManifestCache()

    public var rootViewRenderer: any RootViewRenderer = HTMLRootViewRenderer()

    /// Set a configuration to pre-render matching Initial Visits with an external SSR server.
    public var ssr: InertiaSSRConfiguration?

    public var exposeSharedPropKeys = true
    var shares: [InertiaShare] = []

    public var jsonEncoder: JSONEncoder

    public init() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.jsonEncoder = encoder
    }
}

private enum ConfigurationKey: StorageKey, LockKey {
    typealias Value = InertiaConfiguration
}

extension Application {
    public var inertia: InertiaConfiguration {
        get {
            locks.lock(for: ConfigurationKey.self).withLock {
                if let configuration = storage[ConfigurationKey.self] { return configuration }
                let configuration = InertiaConfiguration()
                storage[ConfigurationKey.self] = configuration
                return configuration
            }
        }
        _modify {
            let lock = locks.lock(for: ConfigurationKey.self)
            lock.lock()
            defer { lock.unlock() }
            var configuration = storage[ConfigurationKey.self] ?? InertiaConfiguration()
            defer { storage[ConfigurationKey.self] = configuration }
            yield &configuration
        }
    }
}
