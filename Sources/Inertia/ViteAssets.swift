import Foundation

/// Loads Vite entrypoint tags for a Root View. Paths in the manifest are relative to `assetBase`.
public struct ViteAssets: Sendable {
    public let manifest: URL
    public let assetBase: String
    public let hotFile: URL?
    public let devServerURL: URL?

    public init(manifest: URL, assetBase: String = "/build", hotFile: URL? = nil, devServerURL: URL? = nil) {
        self.manifest = manifest
        self.assetBase = assetBase
        self.hotFile = hotFile
        self.devServerURL = devServerURL
    }

    private func developmentServer() throws -> String? {
        let base: String
        if let devServerURL {
            base = devServerURL.absoluteString
        } else if let hotFile {
            do {
                base = try String(contentsOf: hotFile, encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                return nil
            }
        } else {
            return nil
        }
        guard let url = URLComponents(string: base), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else {
            throw ViteError("Expected an HTTP or HTTPS Vite development server URL.")
        }
        return base
    }

    func load(using cache: ViteManifestCache) throws -> ViteSource {
        if let server = try developmentServer() { return .development(server) }
        return .production(try cache.load(manifest))
    }

    func tags(for entries: [String], source: ViteSource) throws -> String {
        switch source {
        case .development(let server):
            return (["@vite/client"] + entries).map { script(assetURL($0, base: server)) }.joined(separator: "\n")
        case .production(let snapshot):
            return try productionTags(for: entries, manifest: snapshot.chunks)
        }
    }

    private func productionTags(for entries: [String], manifest: [String: ViteChunk]) throws -> String {
        var styles: [String] = []
        var scripts: [String] = []
        var preloads: [String] = []
        var visited = Set(entries)

        func chunk(for key: String) throws -> ViteChunk {
            guard let chunk = manifest[key] else {
                throw ViteError("Vite manifest \(self.manifest.path) has no entry for '\(key)'.")
            }
            return chunk
        }

        func stylesheet(_ file: String) -> String {
            #"<link rel="stylesheet" href="\#(assetURL(file, base: assetBase))">"#
        }

        func collectImports(of parent: ViteChunk) throws {
            for key in parent.imports ?? [] where visited.insert(key).inserted {
                let imported = try chunk(for: key)
                try collectImports(of: imported)
                styles.append(contentsOf: (imported.css ?? []).map(stylesheet))
                if imported.file.hasSuffix(".css") {
                    styles.append(stylesheet(imported.file))
                } else {
                    preloads.append(#"<link rel="modulepreload" href="\#(assetURL(imported.file, base: assetBase))">"#)
                }
            }
        }

        for key in entries {
            let entry = try chunk(for: key)
            styles.append(contentsOf: (entry.css ?? []).map(stylesheet))
            try collectImports(of: entry)
            if entry.file.hasSuffix(".css") {
                styles.append(stylesheet(entry.file))
            } else {
                scripts.append(script(assetURL(entry.file, base: assetBase)))
            }
        }

        var emitted = Set<String>()
        return (styles + scripts + preloads).filter { emitted.insert($0).inserted }.joined(separator: "\n")
    }

    private func assetURL(_ file: String, base: String) -> String {
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return (prefix + file.drop(while: { $0 == "/" }))
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func script(_ url: String) -> String {
        #"<script type="module" src="\#(url)"></script>"#
    }
}

// Vite loads run on Vapor's blocking thread pool. Only cache access and decoding share the lock.
final class ViteManifestCache: @unchecked Sendable {
    private let lock = NSLock()
    private var manifests: [URL: ViteManifest] = [:]

    func load(_ url: URL) throws -> ViteManifest {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ViteError("Could not read Vite manifest at \(url.path): \(error.localizedDescription)")
        }
        return try lock.withLock {
            if let cached = manifests[url], cached.data == data { return cached }
            let snapshot = try ViteManifest(data: data, url: url)
            manifests[url] = snapshot
            return snapshot
        }
    }
}

private struct ViteError: LocalizedError, CustomStringConvertible {
    let description: String
    var errorDescription: String? { description }

    init(_ description: String) { self.description = description }
}

enum ViteSource: Sendable {
    case development(String)
    case production(ViteManifest)
}

struct ViteChunk: Decodable, Sendable {
    let file: String
    let css: [String]?
    let imports: [String]?
}

struct ViteManifest: Sendable {
    let data: Data
    let version: String
    let chunks: [String: ViteChunk]

    init(data: Data, url: URL) throws {
        self.data = data
        // FNV-1a is stable across processes and platforms, unlike Swift's Hasher.
        let hash = data.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        version = String(hash, radix: 16)
        do {
            chunks = try JSONDecoder().decode([String: ViteChunk].self, from: data)
        } catch {
            throw ViteError("Invalid Vite manifest at \(url.path): \(error)")
        }
    }
}
