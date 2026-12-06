import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct SharedPropTests {
    @Test func pageAndRequestPropsOverrideGroupAndGlobalShares() async throws {
        struct Details: Encodable { var locale = "id"; var page = "page" }

        try await withApp(configure: { app in
            app.inertia.share(["site": .value("global"), "group": .value("global"), "page": .value("global")])
            let group = app.grouped(InertiaShareMiddleware(["group": .value("group"), "user": .value("group")]))
            group.get("details") { req in
                req.inertia.share(["user": .value("request"), "page": .value("request")])
                return req.inertia.render("Details", props: Details())
            }
            app.get("public") { req in req.inertia.render("Public", props: ["site": .value("page")]) }
        }) { app in
            try await app.testing().test(.GET, "/details", headers: ["X-Inertia": "true"]) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                let props = try #require(page["props"] as? [String: Any])
                #expect(props["site"] as? String == "global")
                #expect(props["group"] as? String == "group")
                #expect(props["user"] as? String == "request")
                #expect(props["page"] as? String == "page")
                #expect(props["locale"] as? String == "id")
                #expect(page["sharedProps"] as? [String] == ["group", "page", "site", "user"])
            }
            app.inertia.exposeSharedPropKeys = false
            try await app.testing().test(.GET, "/public", headers: ["X-Inertia": "true"]) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                let props = try #require(page["props"] as? [String: Any])
                #expect(props["site"] as? String == "page")
                #expect(props["user"] == nil)
                #expect(page["sharedProps"] == nil)
            }
        }
    }

    @Test func structPageDeepMergesSharedObjectsAndReplacesArrays() async throws {
        struct Profile: Encodable {
            let name = "new"
            let tags = ["page"]
        }
        struct Account: Encodable { let profile = Profile() }

        try await withApp(configure: { app in
            app.inertia.share(["profile": .object([
                "name": .value("old"), "tags": .value(["shared"]), "locale": .value("de"),
            ])])
            app.get("account") { req in
                req.inertia.share(["profile": .value(["locale": "fr", "timezone": "UTC"])])
                return req.inertia.render("Account", props: Account())
            }
        }) { app in
            try await app.testing().test(.GET, "/account", headers: ["X-Inertia": "true"]) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                let props = try #require(page["props"] as? [String: Any])
                let profile = try #require(props["profile"] as? [String: Any])
                #expect(profile["name"] as? String == "new")
                #expect(profile["tags"] as? [String] == ["page"])
                #expect(profile["locale"] as? String == "fr")
                #expect(profile["timezone"] as? String == "UTC")
            }
        }
    }

    @Test func dottedSharedNamesAdvertiseTheirTopLevelKey() async throws {
        try await withApp(configure: { app in
            app.inertia.share(["auth.name": .value("Ayu"), "auth.roles": .value(["editor"])])
            app.get("account") { req in req.inertia.render("Account") }
        }) { app in
            let headers: HTTPHeaders = ["X-Inertia": "true", "X-Inertia-Partial-Component": "Account",
                "X-Inertia-Partial-Data": "auth.name"]
            try await app.testing().test(.GET, "/account", headers: headers) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                let props = try #require(page["props"] as? [String: Any])
                #expect(props["auth"] as? [String: String] == ["name": "Ayu"])
                #expect(page["sharedProps"] as? [String] == ["auth"])
            }
        }
    }
}
