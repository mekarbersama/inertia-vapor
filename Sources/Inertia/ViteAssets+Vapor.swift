import Vapor

extension ViteAssets {
    /// Generates HTML tags for these entrypoints and their static imports.
    public func tags(for entries: [String], on request: Request) async throws -> String {
        try tags(for: entries, source: await source(on: request))
    }

    fileprivate func source(on request: Request) async throws -> ViteSource {
        let key = RequestViteSources.Key(manifest: manifest, hotFile: hotFile, devServerURL: devServerURL)
        if let source = request.storage[RequestViteSources.self]?[key] { return source }
        // Pin the version and Root View tags to the same build throughout this Visit.
        let app = request.application
        let cache = app.inertia.viteManifests
        let source = try await app.threadPool.runIfActive { try self.load(using: cache) }
        var sources = request.storage[RequestViteSources.self] ?? [:]
        sources[key] = source
        request.storage[RequestViteSources.self] = sources
        return source
    }
}

extension AssetVersion {
    /// Use the hash of the production manifest as the Asset Version. HMR uses an unversioned page.
    public static func viteManifest(_ assets: ViteAssets) -> Self {
        Self { request in
            switch try await assets.source(on: request) {
            case .development: return nil
            case .production(let manifest): return manifest.version
            }
        }
    }

    /// Use a production Vite manifest at a filesystem URL as the Asset Version.
    public static func viteManifest(_ manifest: URL) -> Self {
        viteManifest(ViteAssets(manifest: manifest))
    }
}

private enum RequestViteSources: StorageKey {
    struct Key: Hashable {
        let manifest: URL
        let hotFile: URL?
        let devServerURL: URL?
    }

    typealias Value = [Key: ViteSource]
}
