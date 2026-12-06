import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct ViteTests {
    private func fixtureDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private func install(_ assets: ViteAssets, entries: [String], on app: Application) {
        app.inertia.rootViewRenderer = HTMLRootViewRenderer { context, request in
            let tags = try await assets.tags(for: entries, on: request)
            return "<html><head>\(tags)</head><body>\(context.pageScriptTag)\(context.appMountElement)</body></html>"
        }
        app.get("page") { $0.inertia.render("Page") }
    }

    @Test func hotFileAndExplicitServerLoadDevelopmentModulesOnInitialVisits() async throws {
        let directory = try fixtureDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let hot = directory.appendingPathComponent("vite.hot")
        try "http://localhost:5173/dev/\n".write(to: hot, atomically: true, encoding: .utf8)
        for explicit in [nil, URL(string: "https://vite.example.test")!] as [URL?] {
            let assets = ViteAssets(manifest: directory.appendingPathComponent("manifest.json"),
                                    hotFile: hot, devServerURL: explicit)
            try await withApp(configure: { app in
                app.inertia.assetVersion = .viteManifest(assets)
                app.middleware.use(InertiaMiddleware())
                install(assets, entries: ["src/app.ts?x=1&y=2"], on: app)
            }) { app in
                let base = explicit?.absoluteString ?? "http://localhost:5173/dev"
                try await app.testing().test(.GET, "/page") { response async in
                    #expect(response.status == .ok)
                    #expect(response.body.string.contains(#""version":null"#))
                    #expect(response.body.string.contains(#"<script type="module" src="\#(base)/@vite/client"></script>"#))
                    #expect(response.body.string.contains(#"<script type="module" src="\#(base)/src/app.ts?x=1&amp;y=2"></script>"#))
                }
            }
        }
    }

    @Test func initialVisitIncludesEntryAndStaticImportAssetsInManifestOrder() async throws {
        let directory = try fixtureDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = directory.appendingPathComponent("manifest.json")
        let json = #"""
        {
          "app.ts": {"file":"a/app-v2.js","css":["a/app-v2.css"],"imports":["_shared","_deep"],"dynamicImports":["lazy"]},
          "_shared": {"file":"a/shared-v2.js","css":["a/shared-v2.css"],"imports":["_deep"]},
          "_deep": {"file":"a/deep-v2.js","css":["a/deep-v2.css"],"imports":["_shared"]},
          "lazy": {"file":"a/lazy-v2.js","css":["a/lazy-v2.css"]},
          "print.css": {"file":"a/print&wide.css"}
        }
        """#
        try json.write(to: manifest, atomically: true, encoding: .utf8)
        let assets = ViteAssets(manifest: manifest, assetBase: "/dist/", hotFile: directory.appendingPathComponent("hot"))
        try await withApp(configure: { app in
            install(assets, entries: ["app.ts", "print.css", "app.ts"], on: app)
        }) { app in
            try await app.testing().test(.GET, "/page") { response async in
                #expect(response.status == .ok)
                let head = """
                <head><link rel="stylesheet" href="/dist/a/app-v2.css">
                <link rel="stylesheet" href="/dist/a/deep-v2.css">
                <link rel="stylesheet" href="/dist/a/shared-v2.css">
                <link rel="stylesheet" href="/dist/a/print&amp;wide.css">
                <script type="module" src="/dist/a/app-v2.js"></script>
                <link rel="modulepreload" href="/dist/a/deep-v2.js">
                <link rel="modulepreload" href="/dist/a/shared-v2.js"></head>
                """
                #expect(response.body.string.contains(head))
            }
        }
    }

    @Test func unavailableManifestsAndUnknownEntrypointsExplainInitialVisitFailures() async throws {
        let directory = try fixtureDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = directory.appendingPathComponent("manifest.json")
        try await withApp(configure: { app in
            install(ViteAssets(manifest: manifest), entries: ["missing.ts"], on: app)
        }) { app in
            let http = try app.testing()
            let missing = try await http.sendRequest(.GET, "/page")
            #expect(missing.status == .internalServerError)
            #expect(missing.body.string.contains("manifest.json"))

            try "{}".write(to: manifest, atomically: true, encoding: .utf8)
            let unknown = try await http.sendRequest(.GET, "/page")
            #expect(unknown.status == .internalServerError)
            #expect(unknown.body.string.contains("missing.ts"))
        }
    }

    @Test func redeployChangesAssetTagsAndReloadsClientsEvenWithTheSameManifestTimestamp() async throws {
        let directory = try fixtureDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = directory.appendingPathComponent("manifest.json")
        let assets = ViteAssets(manifest: manifest)
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        func deploy(_ file: String) throws {
            try #"{"app.ts":{"file":"\#(file)"}}"#.write(to: manifest, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: manifest.path)
        }
        try deploy("a.js")
        try await withApp(configure: { app in
            app.inertia.assetVersion = .viteManifest(assets)
            app.middleware.use(InertiaMiddleware())
            install(assets, entries: ["app.ts"], on: app)
        }) { app in
            let http = try app.testing()
            let initial = try await http.sendRequest(.GET, "/page")
            let open = try #require(initial.body.string.range(of: #"<script data-page="app" type="application/json">"#))
            let script = initial.body.string[open.upperBound...]
            let end = try #require(script.range(of: "</script>"))
            let page = try #require(JSONSerialization.jsonObject(with: Data(script[..<end.lowerBound].utf8)) as? [String: Any])
            let version = try #require(page["version"] as? String)
            #expect(initial.body.string.contains(#"src="/build/a.js""#))
            let headers: HTTPHeaders = ["X-Inertia": "true", "X-Inertia-Version": version]
            let current = try await http.sendRequest(.GET, "/page", headers: headers)
            #expect(current.status == .ok)

            try deploy("b.js")
            let stale = try await http.sendRequest(.GET, "/page?mode=x", headers: headers)
            #expect(stale.status == .conflict)
            #expect(stale.headers.first(name: "X-Inertia-Location") == "/page?mode=x")
            let nextVersion = try #require(stale.headers.first(name: "X-Inertia-Version"))
            #expect(nextVersion != version)
            let reload = try await http.sendRequest(.GET, "/page")
            #expect(reload.body.string.contains(#"src="/build/b.js""#))

            try deploy("a.js")
            let rollback = try await http.sendRequest(.GET, "/page", headers: headers)
            #expect(rollback.status == .ok)
        }
    }

    @Test func changingTheManifestDuringAnInitialVisitKeepsThatDocumentsAssetsConsistent() async throws {
        let directory = try fixtureDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = directory.appendingPathComponent("manifest.json")
        try #"{"app.ts":{"file":"first.js"}}"#.write(to: manifest, atomically: true, encoding: .utf8)
        try await withApp(configure: { app in
            app.inertia.assetVersion = .viteManifest(manifest)
            app.inertia.rootViewRenderer = HTMLRootViewRenderer { context, request in
                try #"{"app.ts":{"file":"second.js"}}"#.write(to: manifest, atomically: true, encoding: .utf8)
                let assets = ViteAssets(manifest: manifest, assetBase: "/dist")
                let tags = try await assets.tags(for: ["app.ts"], on: request)
                return "<head>\(tags)</head><body>\(context.pageScriptTag)\(context.appMountElement)</body>"
            }
            app.get("page") { $0.inertia.render("Page") }
        }) { app in
            let first = try await app.testing().sendRequest(.GET, "/page")
            #expect(first.body.string.contains(#"src="/dist/first.js""#))
            let second = try await app.testing().sendRequest(.GET, "/page")
            #expect(second.body.string.contains(#"src="/dist/second.js""#))
        }
    }
}
