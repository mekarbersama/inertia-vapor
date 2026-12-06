import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct RenderTests {
    @Test func inertiaVisitReturnsThePageObject() async throws {
        try await withApp(configure: { app in
            app.get("reports") { req in
                req.inertia.render("Reports/Index", props: ["count": .value(7)])
            }
        }) { app in
            try await app.testing().test(.GET, "/reports?q=last%20week&q=today", headers: ["X-Inertia": "true"]) { res async throws in
                #expect(res.status == .ok)
                #expect(res.headers.contentType == .json)
                #expect(res.headers.first(name: "X-Inertia") == "true")
                #expect(res.headers[.vary].contains("X-Inertia"))
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                #expect(page["component"] as? String == "Reports/Index")
                #expect(page["url"] as? String == "/reports?q=last%20week&q=today")
                #expect(page["version"] is NSNull)
                #expect((page["props"] as? [String: Any])?["count"] as? Int == 7)
            }
        }
    }

    @Test func initialVisitEmbedsAnEscapedPageObjectAndMount() async throws {
        let message = "</script><b>Hello</b>"
        try await withApp(configure: { app in
            app.get("home") { req in
                req.inertia.render("Home", props: ["message": .value(message)])
            }
        }) { app in
            try await app.testing().test(.GET, "/home", headers: ["X-Inertia": "false"]) { res async throws in
                #expect(res.status == .ok)
                #expect(res.headers.contentType == .html)
                #expect(res.headers.first(name: "X-Inertia") == nil)
                #expect(res.headers[.vary].contains("X-Inertia"))
                let html = res.body.string
                #expect(html.contains(#"<div id="app"></div>"#))
                let start = try #require(html.range(of: #"<script data-page="app" type="application/json">"#)).upperBound
                let end = try #require(html[start...].range(of: "</script>")).lowerBound
                let json = html[start..<end]
                #expect(!json.contains("<"))
                #expect(json.contains(#"\u003c"#))
                let page = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
                #expect((page["props"] as? [String: Any])?["message"] as? String == message)
            }
        }
    }

    private struct Event: Encodable, Sendable {
        let startsAt = Date(timeIntervalSince1970: 0)
    }

    @Test func structPropsUseTheConfiguredEncoder() async throws {
        for custom in [false, true] {
            try await withApp(configure: { app in
                if custom {
                    let encoder = JSONEncoder()
                    encoder.dateEncodingStrategy = .secondsSince1970
                    encoder.keyEncodingStrategy = .convertToSnakeCase
                    app.inertia.jsonEncoder = encoder
                }
                app.get("event") { req in req.inertia.render("Event", props: Event()) }
            }) { app in
                try await app.testing().test(.GET, "/event", headers: ["X-Inertia": "true"]) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    let props = try #require(page["props"] as? [String: Any])
                    if custom {
                        #expect(props["starts_at"] as? Int == 0)
                    } else {
                        #expect(props["startsAt"] as? String == "1970-01-01T00:00:00Z")
                    }
                }
            }
        }
    }

    @Test func rootViewReceivesViewDataAndCustomStatus() async throws {
        try await withApp(configure: { app in
            app.inertia.rootViewRenderer = HTMLRootViewRenderer { context, _ in
                let title = context.viewData["title"] as? String ?? ""
                let lang = context.viewData["lang"] as? String ?? ""
                return """
                <html lang="\(lang)"><head><title>\(title)</title>\(context.ssrHead)</head>
                <body data-component="\(context.page.component)">\(context.pageScriptTag)\(context.appMountElement)</body></html>
                """
            }
            app.get("missing") { req in
                req.inertia.render("Missing").withViewData(["lang": "en", "title": "old"])
                    .status(.notFound).withViewData(["title": "Server-only title"])
            }
        }) { app in
            try await app.testing().test(.GET, "/missing") { res async throws in
                #expect(res.status == .notFound)
                #expect(res.body.string.contains(#"<html lang="en"><head><title>Server-only title</title></head>"#))
                #expect(res.body.string.contains(#"<body data-component="Missing"><script data-page="app""#))
            }
            try await app.testing().test(.GET, "/missing", headers: ["X-Inertia": "true"]) { res async in
                #expect(res.status == .notFound)
                #expect(!res.body.string.contains("Server-only title"))
                #expect(!res.body.string.contains("viewData"))
            }
        }
    }

    @Test func staticRouteRendersItsComponentAndProps() async throws {
        try await withApp(configure: { app in
            app.inertia("info", "about", component: "About", props: ["revision": .value(3)])
        }) { app in
            try await app.testing().test(.GET, "/info/about", headers: ["X-Inertia": "true"]) { res async throws in
                #expect(res.status == .ok)
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                #expect(page["component"] as? String == "About")
                #expect((page["props"] as? [String: Any])?["revision"] as? Int == 3)
            }
        }
    }
    @Test func customKeyEncodingPreservesProtocolKeys() async throws {
        struct UppercaseKey: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue.uppercased() }
            init?(intValue: Int) { return nil }
        }

        try await withApp(configure: { app in
            app.inertia.jsonEncoder.keyEncodingStrategy = .custom { keys in
                UppercaseKey(stringValue: keys.last!.stringValue)
            }
            app.get("events") { req in req.inertia.render("Events", props: Event()) }
        }) { app in
            try await app.testing().test(.GET, "/events", headers: ["X-Inertia": "true"]) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                #expect(page["component"] as? String == "Events")
                #expect((page["props"] as? [String: Any])?["STARTSAT"] as? String == "1970-01-01T00:00:00Z")
            }
        }
    }
}
