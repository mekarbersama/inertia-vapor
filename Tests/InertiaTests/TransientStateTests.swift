import Foundation
import Inertia
import NIOConcurrencyHelpers
import Testing
import VaporTesting

@Suite struct TransientStateTests {
    @Test func redirectAndVersionMismatchPreserveFlashUntilASuccessfulPage() async throws {
        try await withApp { app in
            app.middleware.use(app.sessions.middleware)
            app.middleware.use(InertiaMiddleware())
            app.inertia.assetVersion = "current"
            app.post("submit") { req in
                try req.inertia.flash("notice", ["count": 3])
                try req.inertia.withErrors(["email": "Already registered"])
                try req.inertia.preserveFragment()
                return req.inertia.redirectBack()
            }
            app.get("broken") { req in
                req.inertia.render("Broken", props: ["failed": .lazy { throw Abort(.badRequest) }])
            }
            app.get("form") { req in req.inertia.render("Form") }

            let submitted = try await app.testing().sendRequest(.POST, "/submit", headers: [
                "X-Inertia": "true", "Referer": "/form", "X-Inertia-Error-Bag": "account",
            ])
            #expect(submitted.status == .seeOther)
            let cookie = try #require(submitted.headers.setCookie?["vapor-session"]?.string)
            var headers: HTTPHeaders = ["Cookie": "vapor-session=\(cookie)", "X-Inertia": "true", "X-Inertia-Version": "old"]
            let mismatch = try await app.testing().sendRequest(.GET, "/form", headers: headers)
            #expect(mismatch.status == .conflict)
            headers.replaceOrAdd(name: "X-Inertia-Version", value: "current")
            let failed = try await app.testing().sendRequest(.GET, "/broken", headers: headers)
            #expect(failed.status == .badRequest)
            headers.add(name: "X-Inertia-Partial-Component", value: "Form")
            headers.add(name: "X-Inertia-Partial-Data", value: "other")
            let delivered = try await app.testing().sendRequest(.GET, "/form", headers: headers)
            let page = try #require(JSONSerialization.jsonObject(with: Data(delivered.body.readableBytesView)) as? [String: Any])
            #expect(page["flash"] as? [String: [String: Int]] == ["notice": ["count": 3]])
            #expect(page["preserveFragment"] as? Bool == true)
            let props = try #require(page["props"] as? [String: Any])
            #expect(props["flash"] == nil)
            #expect(props["errors"] as? [String: [String: String]] == ["account": ["email": "Already registered"]])

            let next = try await app.testing().sendRequest(.GET, "/form", headers: headers)
            let nextPage = try #require(JSONSerialization.jsonObject(with: Data(next.body.readableBytesView)) as? [String: Any])
            #expect(nextPage["flash"] == nil)
            #expect(nextPage["preserveFragment"] == nil)
            #expect((nextPage["props"] as? [String: Any])?["errors"] as? [String: String] == [:])
        }
    }

    @Test func statelessPagesAllowResponseFlashAndAlwaysIncludeErrors() async throws {
        try await withApp { app in
            app.get("local") { req in
                try req.inertia.flash("session", "unavailable")
                try req.inertia.withErrors(["email": "unavailable"])
                return req.inertia.render("Local").flash("notice", "Saved").preserveFragment()
            }

            let response = try await app.testing().sendRequest(.GET, "/local", headers: ["X-Inertia": "true"])
            let page = try #require(JSONSerialization.jsonObject(with: Data(response.body.readableBytesView)) as? [String: Any])
            #expect(page["flash"] as? [String: String] == ["notice": "Saved"])
            #expect(page["preserveFragment"] as? Bool == true)
            #expect((page["props"] as? [String: Any])?["errors"] as? [String: String] == [:])
        }
    }

    @Test func transientStateFollowsThePageReturnedByTheMiddleware() async throws {
        try await withApp { app in
            app.middleware.use(app.sessions.middleware)
            app.middleware.use(InertiaMiddleware { req, _ in req.inertia.render("Error") })
            app.post("redirect") { req async throws -> Response in
                try req.inertia.flash("message", "Retained")
                _ = try await req.inertia.render("Unused").flash("notice", "Redirected")
                    .preserveFragment().clearHistory().encodeResponse(for: req)
                return req.redirect(to: "/missing")
            }
            app.get("missing") { req in req.inertia.render("Original").status(.notFound) }
            app.get("home") { req in req.inertia.render("Home") }

            let redirect = try await app.testing().sendRequest(.POST, "/redirect", headers: ["X-Inertia": "true"])
            #expect(redirect.status == .seeOther)
            let cookie = try #require(redirect.headers.setCookie?["vapor-session"]?.string)
            let headers: HTTPHeaders = ["Cookie": "vapor-session=\(cookie)", "X-Inertia": "true"]
            let rendered = try await app.testing().sendRequest(.GET, "/missing", headers: headers)
            #expect(rendered.status == .notFound)
            let page = try #require(JSONSerialization.jsonObject(with: Data(rendered.body.readableBytesView)) as? [String: Any])
            #expect(page["component"] as? String == "Error")
            #expect(page["flash"] as? [String: String] == ["message": "Retained", "notice": "Redirected"])
            #expect(page["preserveFragment"] as? Bool == true)
            #expect(page["clearHistory"] as? Bool == true)
            let next = try await app.testing().sendRequest(.GET, "/home", headers: headers)
            let later = try #require(JSONSerialization.jsonObject(with: Data(next.body.readableBytesView)) as? [String: Any])
            #expect(later["flash"] == nil)
            #expect(later["preserveFragment"] == nil)
            #expect(later["clearHistory"] == nil)
        }
    }

    struct EarlyFlash: AsyncMiddleware {
        func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
            try request.inertia.flash("early", "Before Inertia middleware")
            return try await next.respond(to: request)
        }
    }

    @Test func earlyWritesCannotInitializeAnUnconfirmedSession() async throws {
        try await withApp { app in
            app.middleware.use(EarlyFlash())
            app.middleware.use(app.sessions.middleware)
            app.middleware.use(InertiaMiddleware())
            app.get("check") { req in
                try req.inertia.flash("safe", true)
                return req.inertia.render("Check")
            }

            let response = try await app.testing().sendRequest(.GET, "/check", headers: ["X-Inertia": "true"])
            let page = try #require(JSONSerialization.jsonObject(with: Data(response.body.readableBytesView)) as? [String: Any])
            #expect(page["flash"] as? [String: Bool] == ["safe": true])
        }
    }

    @Test(arguments: [false, true]) func overlappingPageAndRedirectClaimEachMessageOnce(failed: Bool) async throws {
        // Hold the initial visit after the page has been encoded but before delivery.
        let (started, start) = AsyncStream<Void>.makeStream()
        let (resumed, resume) = AsyncStream<Void>.makeStream()
        try await withApp { app in
            app.middleware.use(app.sessions.middleware)
            app.middleware.use(InertiaMiddleware())
            app.inertia.rootViewRenderer = HTMLRootViewRenderer { context, _ in
                start.finish()
                for await _ in resumed {}
                if failed { throw Abort(.badRequest) }
                return context.pageScriptTag
            }
            app.post("save", ":notice") { req in
                let value = try req.parameters.require("notice")
                try req.inertia.flash("notice", value)
                if value == "first" { try req.inertia.flash("original", "originalMessage") }
                return req.redirect(to: "/page")
            }
            app.get("page") { $0.inertia.render("Page") }
            let client = try app.testing()
            let submitted = try await client.sendRequest(.POST, "/save/first")
            let cookie = try #require(submitted.headers.setCookie?["vapor-session"]?.string)
            let cookieHeaders: HTTPHeaders = ["Cookie": "vapor-session=\(cookie)"]
            let visitHeaders: HTTPHeaders = ["Cookie": "vapor-session=\(cookie)", "X-Inertia": "true"]
            async let slow = client.sendRequest(.GET, "/page", headers: cookieHeaders)
            for await _ in started {}
            let concurrent = try await client.sendRequest(.GET, "/page", headers: visitHeaders)
            #expect(!concurrent.body.string.contains("first"))
            _ = try await client.sendRequest(.POST, "/save/second", headers: cookieHeaders)
            resume.finish()
            let rendered = try await slow
            #expect(rendered.status == (failed ? .badRequest : .ok))
            #expect(rendered.body.string.contains("originalMessage") == !failed)
            let later = try await client.sendRequest(.GET, "/page", headers: visitHeaders)
            #expect(later.body.string.contains("second"))
            #expect(!later.body.string.contains("first"))
            #expect(later.body.string.contains("originalMessage") == failed)
            let final = try await client.sendRequest(.GET, "/page", headers: visitHeaders)
            #expect(!final.body.string.contains("second"))
            #expect(!final.body.string.contains("originalMessage"))
        }
    }

    @Test func customStoreDeliversFlashCreatedByAPropOnTheSamePage() async throws {
        struct Store: InertiaFlashStore {
            let document = NIOLockedValueBox<String?>(nil)
            func read(on request: Request) -> String? { document.withLockedValue { $0 } }
            func write(_ value: String?, on request: Request) { document.withLockedValue { $0 = value } }
        }
        try await withApp { app in
            app.inertia.flashStore = Store()
            app.middleware.use(InertiaMiddleware())
            app.get("page") { req in
                req.inertia.render("Page", props: ["name": .lazy { req in
                    try req.inertia.flash("message", "Ready")
                    return "Name"
                }])
            }
            app.get("other") { $0.inertia.render("Other") }
            let client = try app.testing()
            let page = try await client.sendRequest(.GET, "/page", headers: ["X-Inertia": "true"])
            #expect(page.body.string.contains("Ready"))
            let other = try await client.sendRequest(.GET, "/other", headers: ["X-Inertia": "true"])
            #expect(!other.body.string.contains("Ready"))
        }
    }
}
