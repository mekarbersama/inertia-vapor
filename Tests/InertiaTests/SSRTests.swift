import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct SSRTests {
    private struct StubClient: Client {
        let eventLoop: any EventLoop
        let respond: @Sendable (ClientRequest) throws -> ClientResponse

        func delegating(to eventLoop: any EventLoop) -> any Client {
            Self(eventLoop: eventLoop, respond: respond)
        }

        func send(_ request: ClientRequest) -> EventLoopFuture<ClientResponse> {
            eventLoop.makeCompletedFuture { try respond(request) }
        }
    }

    @Test func initialVisitPostsThePageAndRendersTheSSRHeadAndMount() async throws {
        try await withApp(configure: { app in
            app.inertia.ssr = .init()
            app.clients.use { app in
                StubClient(eventLoop: app.eventLoopGroup.next()) { request in
                    #expect(request.method == .POST)
                    #expect(request.url.string == "http://127.0.0.1:13714/render")
                    #expect(request.timeout == .seconds(2))
                    #expect(request.headers.contentType == .json)
                    let body = try #require(request.body)
                    let page = try #require(JSONSerialization.jsonObject(with: Data(body.readableBytesView)) as? [String: Any])
                    #expect(page["component"] as? String == "Products")
                    #expect(page["url"] as? String == "/products?featured=1")
                    #expect(page["version"] is NSNull)
                    #expect((page["props"] as? [String: Any])?["name"] as? String == "<Lamp>")
                    return ClientResponse(status: .ok, headers: ["Content-Type": "application/json"], body: .init(string:
                        #"{"head":["<title data-inertia>Products</title>"],"body":"<div id=\"app\">Rendered</div>"}"#
                    ))
                }
            }
            app.get("products") { req in req.inertia.render("Products", props: ["name": .value("<Lamp>")]) }
        }) { app in
            try await app.testing().test(.GET, "/products?featured=1") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("<title data-inertia>Products</title></head>"))
                #expect(res.body.string.contains(#"\u003cLamp>"#))
                #expect(res.body.string.contains(#"</script><div id="app">Rendered</div>"#))
            }
        }
    }

    @Test func officialRendererBodyHydratesWithOneEscapedPageScript() async throws {
        try await withApp(configure: { app in
            app.inertia.ssr = .init(endpoint: "http://localhost:5173/__inertia_ssr", timeout: .milliseconds(75))
            app.clients.use { app in
                StubClient(eventLoop: app.eventLoopGroup.next()) { request in
                    #expect(request.url.string == "http://localhost:5173/__inertia_ssr")
                    #expect(request.timeout == .milliseconds(75))
                    let body = #"<script data-page="app" type="application/json">{"component":"Home","url":"\/","props":{"label":"\u003c!"},"version":null}</script><div data-server-rendered="true" id="app">Home</div>"#
                    var response = ClientResponse(status: .ok)
                    try response.content.encode(SSRDocument(head: [], body: body))
                    return response
                }
            }
            app.get { req in req.inertia.render("Home", props: ["label": .value("<!")]) }
        }) { app in
            try await app.testing().test(.GET, "/") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.components(separatedBy: #"data-page="app""#).count == 2)
                #expect(res.body.string.contains(#"\u003c!"#))
                #expect(res.body.string.contains(#"</script><div data-server-rendered="true" id="app">Home</div>"#))
            }
        }
    }

    private struct SSRDocument: Content {
        let head: [String]
        let body: String
    }

    @Test func inertiaVisitsAndFilteredInitialVisitsBypassSSR() async throws {
        try await withApp(configure: { app in
            app.inertia.ssr = .init(routeFilter: { $0.url.path == "/public" })
            app.clients.use { app in
                StubClient(eventLoop: app.eventLoopGroup.next()) { _ in
                    Issue.record("This visit should bypass the SSR Gateway")
                    return ClientResponse(status: .serviceUnavailable)
                }
            }
            app.inertia("public", component: "Public")
            app.inertia("admin", component: "Admin")
        }) { app in
            try await app.testing().test(.GET, "/public", headers: ["X-Inertia": "true"]) { res async in
                #expect(res.status == .ok)
                #expect(res.headers.contentType == .json)
                #expect(res.headers.first(name: "X-Inertia") == "true")
            }
            try await app.testing().test(.GET, "/admin") { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains(#"</script><div id="app"></div>"#))
            }
        }
    }

    enum Failure: CaseIterable {
        case unreachable, timeout, nonSuccessStatus, malformedJSON, missingBodyField

        func response() throws -> ClientResponse {
            switch self {
            case .unreachable: throw URLError(.cannotConnectToHost)
            case .timeout: throw URLError(.timedOut)
            case .nonSuccessStatus:
                var response = ClientResponse(status: .serviceUnavailable)
                try response.content.encode(SSRDocument(head: [], body: "error page"))
                return response
            case .malformedJSON, .missingBodyField:
                return ClientResponse(
                    status: .ok, headers: ["Content-Type": "application/json"],
                    body: .init(string: self == .malformedJSON ? "{" : #"{"head":[]}"#)
                )
            }
        }
    }

    private struct WarningCapture: LoggerFragment {
        let onWarning: @Sendable (Logger.Metadata) -> Void

        func write(_ record: inout LogRecord, to output: inout FragmentOutput) {
            if record.level == .warning { onWarning(record.metadata ?? [:]) }
        }
    }

    @Test(arguments: Failure.allCases) func ssrFailuresLogAndFallBackToClientRendering(_ failure: Failure) async throws {
        _ = try await confirmation("SSR fallback logs a structured warning") { warned in
            try await withApp(configure: { app in
                app.inertia.ssr = .init()
                app.logger = Logger(label: "ssr-test") { label in
                    let capture = WarningCapture { metadata in
                        #expect(metadata["endpoint"]?.description == "http://127.0.0.1:13714/render")
                        #expect(metadata["path"]?.description == "/")
                        #expect(metadata["error"] != nil)
                        warned()
                    }
                    return ConsoleFragmentLogger(fragment: capture.and(MessageFragment()), label: label, console: app.console, level: .warning)
                }
                app.clients.use { StubClient(eventLoop: $0.eventLoopGroup.next()) { _ in try failure.response() } }
                app.get { $0.inertia.render("Home") }
            }) { app in
                try await app.testing().test(.GET, "/") { res async in
                    #expect(res.status == .ok)
                    #expect(res.body.string.contains(#"<script data-page="app" type="application/json">"#))
                    #expect(res.body.string.contains(#"</script><div id="app"></div>"#))
                }
            }
        }
    }

    @Test(arguments: Failure.allCases) func strictSSRPropagatesRendererFailures(_ failure: Failure) async throws {
        try await withApp(configure: { app in
            app.inertia.ssr = .init(throwOnError: true)
            app.clients.use { StubClient(eventLoop: $0.eventLoopGroup.next()) { _ in try failure.response() } }
            app.get { $0.inertia.render("Home") }
        }) { app in
            try await app.testing().test(.GET, "/") { res async in
                #expect(res.status.code >= 500)
                #expect(!res.body.string.contains(#"<div id="app">"#))
            }
        }
    }
}
