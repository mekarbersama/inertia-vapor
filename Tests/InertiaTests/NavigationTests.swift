import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct NavigationTests {
    @Test func versionMismatchReloadsOnlyStaleGetVisits() async throws {
        try await withApp { app in
            app.inertia.assetVersion = "release-2"
            app.middleware.use(InertiaMiddleware())
            app.get("page") { req in req.inertia.render("Page") }
            app.post("page") { req in req.inertia.render("Page") }

            for version in [nil, "release-1"] as [String?] {
                var headers: HTTPHeaders = ["X-Inertia": "true"]
                if let version { headers.add(name: "X-Inertia-Version", value: version) }
                try await app.testing().test(.GET, "/page?tab=a%20b", headers: headers) { res async in
                    #expect(res.status == .conflict)
                    #expect(res.headers.first(name: "X-Inertia-Location") == "/page?tab=a%20b")
                    #expect(res.headers.first(name: "X-Inertia-Version") == "release-2")
                }
            }
            try await app.testing().test(.GET, "/page", headers: ["X-Inertia": "true", "X-Inertia-Version": "release-2"]) { res async throws in
                #expect(res.status == .ok)
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                #expect(page["version"] as? String == "release-2")
            }
            try await app.testing().test(.POST, "/page", headers: ["X-Inertia": "true"]) { res async in
                #expect(res.status == .ok)
            }
            try await app.testing().test(.GET, "/page") { res async in
                #expect(res.status == .ok)
                #expect(res.headers.contentType == .html)
            }
            app.inertia.assetVersion = nil
            try await app.testing().test(.GET, "/page", headers: ["X-Inertia": "true", "X-Inertia-Version": "old"]) { res async in
                #expect(res.status == .ok)
            }
        }
    }

    @Test func mutationRedirectsUseSeeOther() async throws {
        try await withApp { app in
            app.middleware.use(InertiaMiddleware())
            for method in [HTTPMethod.PUT, .PATCH, .DELETE, .POST] {
                for status in [HTTPResponseStatus.movedPermanently, .found] {
                    app.on(method, .constant(String(status.code))) { _ in
                        Response(status: status, headers: ["Location": "/complete"])
                    }
                }
            }

            for method in [HTTPMethod.PUT, .PATCH, .DELETE, .POST] {
                for status in [HTTPResponseStatus.movedPermanently, .found] {
                    try await app.testing().test(method, "/\(status.code)", headers: ["X-Inertia": "true"]) { res async in
                        #expect(res.status == (method == .POST ? status : .seeOther))
                        #expect(res.headers.first(name: .location) == "/complete")
                    }
                    try await app.testing().test(method, "/\(status.code)") { res async in
                        #expect(res.status == status)
                    }
                }
            }
        }
    }

    @Test func emptyVisitsRedirectBackUnlessPrecognitive() async throws {
        try await withApp { app in
            app.middleware.use(InertiaMiddleware())
            app.get("empty") { _ in Response(status: .ok) }
            app.get("no-content") { _ in Response(status: .noContent) }
            app.get("content") { _ in "OK" }

            for (path, status) in [("/empty", HTTPResponseStatus.ok), ("/no-content", .noContent)] {
                try await app.testing().test(.GET, path, headers: ["X-Inertia": "true", "Referer": "/previous?q=1"]) { res async in
                    #expect(res.status == .seeOther)
                    #expect(res.headers.first(name: .location) == "/previous?q=1")
                }
                try await app.testing().test(.GET, path, headers: ["X-Inertia": "true", "Precognition": "true"]) { res async in
                    #expect(res.status == status)
                }
                try await app.testing().test(.GET, path) { res async in
                    #expect(res.status == status)
                }
            }
            try await app.testing().test(.GET, "/content", headers: ["X-Inertia": "true"]) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string == "OK")
            }
        }
    }

    @Test func redirectBackUsesASameOriginLocationOrTheConfiguredFallback() async throws {
        try await withApp { app in
            app.middleware.use(InertiaMiddleware())
            app.get("back") { req in req.inertia.redirectBack() }
            app.get("override") { req in req.inertia.redirectBack(fallback: "/settings") }

            try await app.testing().test(.GET, "/back") { res async in
                #expect(res.headers.first(name: .location) == "/")
            }
            app.inertia.redirectBackFallback = "/home"
            let examples = [
                ("/items?sort=name", "/items?sort=name"),
                ("https://EXAMPLE.test:8443/items?q=1#edit", "/items?q=1#edit"),
                ("https://elsewhere.test/items", "/home"),
                ("https://example.test:444/items", "/home"),
                ("//elsewhere.test/items", "/home"),
                ("notes/recent", "/home"),
                ("https://user@example.test:8443/items", "/home"),
                ("/malformed%zz", "/home"),
            ]
            for (referer, expected) in examples {
                try await app.testing().test(.GET, "/back", headers: ["Host": "example.test:8443", "Referer": referer]) { res async in
                    #expect(res.status == .seeOther)
                    #expect(res.headers.first(name: .location) == expected)
                }
            }
            try await app.testing().test(.GET, "/override") { res async in
                #expect(res.headers.first(name: .location) == "/settings")
            }
            app.inertia.redirectBackFallback = "https://elsewhere.test"
            try await app.testing().test(.GET, "/back") { res async in
                #expect(res.headers.first(name: .location) == "/")
            }
        }
    }

    @Test func externalRedirectSelectsTheVisitProtocol() async throws {
        try await withApp { app in
            app.middleware.use(InertiaMiddleware())
            app.get("out") { req in req.inertia.location("https://docs.example/guide") }

            try await app.testing().test(.GET, "/out", headers: ["X-Inertia": "true"]) { res async in
                #expect(res.status == .conflict)
                #expect(res.headers.first(name: "X-Inertia-Location") == "https://docs.example/guide")
                #expect(res.headers.first(name: .location) == nil)
                #expect(res.headers[.vary].contains("X-Inertia"))
            }
            try await app.testing().test(.GET, "/out") { res async in
                #expect(res.status == .found)
                #expect(res.headers.first(name: .location) == "https://docs.example/guide")
                #expect(res.headers[.vary].contains("X-Inertia"))
            }
        }
    }

    @Test func responseAndRequestHistoryDirectivesOverrideTheGlobalDefault() async throws {
        try await withApp { app in
            app.middleware.use(InertiaMiddleware())
            app.get("default") { req in req.inertia.render("Home") }
            app.get("private") { req in
                req.inertia.encryptHistory(true)
                req.inertia.clearHistory()
                return req.inertia.render("Private")
            }
            app.get("plain") { req in
                req.inertia.encryptHistory(true)
                return req.inertia.render("Public").encryptHistory(false).clearHistory()
            }
            app.get("secure") { req in req.inertia.render("Secure").encryptHistory(true) }

            for (global, path, encrypt, clear) in [
                (false, "/default", false, false), (true, "/default", true, false),
                (false, "/private", true, true), (true, "/plain", false, true),
                (false, "/secure", true, false),
            ] {
                app.inertia.encryptHistory = global
                try await app.testing().test(.GET, path, headers: ["X-Inertia": "true"]) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    #expect(page["encryptHistory"] as? Bool == (encrypt ? true : nil))
                    #expect(page["clearHistory"] as? Bool == (clear ? true : nil))
                }
            }
        }
    }

    @Test func errorPagesRetainTheirHTTPStatus() async throws {
        struct HandlerFailure: Error {}

        try await withApp { app in
            app.middleware.use(InertiaMiddleware(onError: { req, status in
                req.inertia.render("Errors/Show", props: ["status": .value(status.code)])
            }))
            app.get("forbidden") { _ throws -> Response in throw Abort(.forbidden) }
            app.get("unavailable") { _ in Response(status: .serviceUnavailable) }
            app.get("failure") { _ throws -> Response in throw HandlerFailure() }
            app.get("teapot") { _ throws -> Response in throw Abort(.imATeapot) }

            for (path, status) in [
                ("/missing", HTTPResponseStatus.notFound), ("/forbidden", .forbidden),
                ("/unavailable", .serviceUnavailable), ("/failure", .internalServerError),
            ] {
                try await app.testing().test(.GET, path, headers: ["X-Inertia": "true"]) { res async throws in
                    #expect(res.status == status)
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    #expect(page["component"] as? String == "Errors/Show")
                    #expect((page["props"] as? [String: Any])?["status"] as? Int == Int(status.code))
                }
            }
            try await app.testing().test(.GET, "/missing") { res async in
                #expect(res.status == .notFound)
                #expect(res.headers.contentType == .html)
            }
            try await app.testing().test(.GET, "/teapot", headers: ["X-Inertia": "true"]) { res async in
                #expect(res.status == .imATeapot)
                #expect(res.headers.first(name: "X-Inertia") == nil)
            }
        }
    }

    @Test func middlewarePreservesExistingVaryFieldsOnNegotiatedVisits() async throws {
        try await withApp { app in
            app.middleware.use(InertiaMiddleware())
            app.get("blank") { _ in Response(headers: ["Vary": "Accept-Language"]) }

            for headers in [HTTPHeaders(), ["X-Inertia": "true"]] {
                try await app.testing().test(.GET, "/blank", headers: headers) { res async in
                    let vary = res.headers[canonicalForm: .vary].map { String($0).lowercased() }
                    #expect(vary.contains("accept-language"))
                    #expect(vary.contains("x-inertia"))
                }
            }
        }
    }

    @Test func visitsFollowFragmentRedirectsThroughTheClient() async throws {
        try await withApp { app in
            app.middleware.use(InertiaMiddleware())
            for method in [HTTPMethod.GET, .POST] {
                app.on(method, "target") { $0.redirect(to: "/next#section") }
            }
            for method in [HTTPMethod.GET, .POST] {
                for (headers, intercept): (HTTPHeaders, Bool) in [
                    (["X-Inertia": "true"], true), (["X-Inertia": "true", "Purpose": "prefetch"], false), ([:], false),
                ] {
                    let response = try await app.testing().sendRequest(method, "/target", headers: headers)
                    #expect(response.status == (intercept ? .conflict : .seeOther))
                    #expect(response.headers.first(name: intercept ? "X-Inertia-Redirect" : "Location") == "/next#section")
                }
            }
        }
    }
}
