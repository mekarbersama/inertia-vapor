import Foundation
import Inertia
import InertiaLeaf
import Testing
import VaporTesting

@Suite struct LeafRootViewTests {
    private func withRootView(
        template: String = "shell",
        configure: @escaping (Application) throws -> Void,
        test: (Application) async throws -> Void
    ) async throws {
        let fixtures = try #require(Bundle.module.url(forResource: "Views", withExtension: nil))
        // Leaf excludes hidden directories such as SwiftPM's .build from its file source.
        let views = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: fixtures, to: views)
        defer { try? FileManager.default.removeItem(at: views) }
        try await withApp { app in
            app.directory.viewsDirectory = views.path + "/"
            app.inertia.rootViewRenderer = LeafRootViewRenderer(template: template)
            try configure(app)
            try await test(app)
        }
    }

    @Test func leafTagsRenderTheClientMountAndEscapedPageJSON() async throws {
        try await withRootView(configure: { app in
            app.get { req in
                req.inertia.render("Home", props: ["text": .value("</script><div>Hi & bye</div>")])
            }
        }) { app in
            try await app.testing().test(.GET, "/") { res async throws in
                #expect(res.status == .ok)
                let html = res.body.string
                let start = try #require(html.range(of: #"<html><head></head><body><script data-page="app" type="application/json">"#))
                let end = try #require(html.range(of: #"</script><div id="app"></div></body></html>"#))
                let json = html[start.upperBound..<end.lowerBound]
                #expect(json.contains(#"\u003c"#))
                #expect(!json.contains("<"))
                let page = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
                #expect((page["props"] as? [String: Any])?["text"] as? String == "</script><div>Hi & bye</div>")
            }
        }
    }

    private struct Gateway: Client {
        let eventLoop: any EventLoop

        func delegating(to eventLoop: any EventLoop) -> any Client {
            Self(eventLoop: eventLoop)
        }

        func send(_ request: ClientRequest) -> EventLoopFuture<ClientResponse> {
            eventLoop.makeSucceededFuture(ClientResponse(
                status: .ok, headers: ["Content-Type": "application/json"],
                body: .init(string: #"{"head":["<title data-inertia>Contacts</title>"],"body":"<div id=\"app\"><main>Contacts</main></div>"}"#)
            ))
        }
    }

    @Test func leafTagsRenderSSRHeadAndBodyMarkup() async throws {
        try await withRootView(configure: { app in
            app.inertia.ssr = .init(throwOnError: true)
            app.clients.use { Gateway(eventLoop: $0.eventLoopGroup.next()) }
            app.inertia("contacts", component: "Contacts")
        }) { app in
            try await app.testing().test(.GET, "/contacts") { res async in
                #expect(res.status == .ok)
                let html = res.body.string
                #expect(html.contains("<head><title data-inertia>Contacts</title></head>"))
                #expect(html.contains(#"</script><div id="app"><main>Contacts</main></div></body>"#))
                #expect(html.components(separatedBy: #"data-page="app""#).count == 2)
            }
        }
    }

    @Test func viewDataIsEscapedInLeafAndAbsentFromPageObjects() async throws {
        try await withRootView(template: "metadata", configure: { app in
            app.get { req in
                req.inertia.render("Home", props: ["title": .value("Public title")])
                    .withViewData(["meta": ["title": "Private <preview>"], "lang": "fr"])
            }
            app.inertia("second", component: "Second")
        }) { app in
            try await app.testing().test(.GET, "/") { res async throws in
                #expect(res.status == .ok)
                let html = res.body.string
                #expect(html.contains(#"<html lang="fr"><head><title>Private &lt;preview&gt;</title></head>"#))
                let start = try #require(html.range(of: #"<script data-page="app" type="application/json">"#))
                let end = try #require(html.range(of: "</script>"))
                let json = html[start.upperBound..<end.lowerBound]
                #expect(json.contains("Public title"))
                #expect(!json.contains("Private"))
                #expect(!json.contains(#""lang""#))
            }
            try await app.testing().test(.GET, "/second") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("<title></title>"))
                #expect(!res.body.string.contains("Private"))
            }
            try await app.testing().test(.GET, "/", headers: ["X-Inertia": "true"]) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("Public title"))
                #expect(!res.body.string.contains("Private"))
                #expect(!res.body.string.contains(#""lang""#))
            }
        }
    }
}
