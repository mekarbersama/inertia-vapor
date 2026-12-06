import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct DeferredAndOncePropTests {
    private actor Loads {
        var paths = [String]()
        func record(_ path: String) -> String {
            paths.append(path)
            return path
        }
    }

    @Test func fullVisitsAdvertiseDeferredGroupsAndPartialReloadsEvaluateOnlyRequestedPaths() async throws {
        let loads = Loads()
        try await withApp(configure: { app in
            app.get("reports") { req in
                req.inertia.render("Reports", props: [
                    "summary": .value("ready"),
                    "stats": .defer { _ in await loads.record("stats") },
                    "report.detail": .defer { await loads.record("detail") }.group("heavy"),
                ])
            }
        }) { app in
            try await app.testing().test(.GET, "/reports", headers: ["X-Inertia": "true"]) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                #expect(page["deferredProps"] as? [String: [String]] == ["default": ["stats"], "heavy": ["report.detail"]])
                let props = try #require(page["props"] as? [String: Any])
                #expect(props["summary"] as? String == "ready")
                #expect(props["stats"] == nil)
                #expect((props["report"] as? [String: Any])?["detail"] == nil)
            }
            #expect(await loads.paths.isEmpty)
            try await app.testing().test(.GET, "/reports", headers: [
                "X-Inertia": "true", "X-Inertia-Partial-Component": "Reports", "X-Inertia-Partial-Data": "report.detail",
            ]) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                #expect(page["deferredProps"] == nil)
                let props = try #require(page["props"] as? [String: Any])
                #expect(props["report"] as? [String: String] == ["detail": "detail"])
            }
            #expect(await loads.paths == ["detail"])
        }
    }

    @Test func deferredRescueCanSupplyAFallbackOrMarkAPathForClientRetry() async throws {
        enum Failure: Error { case unavailable }
        try await withApp(configure: { app in
            app.get("reports") { req in
                req.inertia.render("Reports", props: [
                    "archive": .defer { throw Failure.unavailable }.rescue { error in
                        error is Failure ? "archived" : "unknown"
                    },
                    "report.rows": .defer { req in
                        guard req.headers.first(name: "X-Retry") == "true" else { throw Failure.unavailable }
                        return [42]
                    }.rescue(),
                ])
            }
        }) { app in
            for retry in [false, true] {
                let headers: HTTPHeaders = [
                    "X-Inertia": "true", "X-Inertia-Partial-Component": "Reports",
                    "X-Inertia-Partial-Data": "archive,report.rows", "X-Retry": String(retry),
                ]
                try await app.testing().test(.GET, "/reports", headers: headers) { res async throws in
                    #expect(res.status == .ok)
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    let props = try #require(page["props"] as? [String: Any])
                    #expect(props["archive"] as? String == "archived")
                    if retry {
                        #expect((props["report"] as? [String: [Int]])?["rows"] == [42])
                        #expect(page["rescuedProps"] == nil)
                    } else {
                        #expect((props["report"] as? [String: Any])?["rows"] == nil)
                        #expect(page["rescuedProps"] as? [String] == ["report.rows"])
                    }
                }
            }
        }
    }

    @Test func oncePropsHonorTheClientCacheUntilRefreshedOrExplicitlyRequested() async throws {
        let loads = Loads()
        try await withApp(configure: { app in
            app.get("countries") { req in
                req.inertia.render("Countries", props: [
                    "catalog": .once { await loads.record("catalog") }.as("countries:v3")
                        .until(Date(timeIntervalSince1970: 1_700_000_000.125)),
                    "revision": .once { _ in await loads.record("revision") }.fresh(true),
                ])
            }
        }) { app in
            for visit in 0...2 {
                var headers: HTTPHeaders = ["X-Inertia": "true"]
                if visit > 0 { headers.add(name: "X-Inertia-Except-Once-Props", value: "countries:v3, revision") }
                if visit == 2 {
                    headers.add(name: "X-Inertia-Partial-Component", value: "Countries")
                    headers.add(name: "X-Inertia-Partial-Data", value: "catalog")
                }
                try await app.testing().test(.GET, "/countries", headers: headers) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    let props = try #require(page["props"] as? [String: Any])
                    let once = try #require(page["onceProps"] as? [String: [String: Any]])
                    #expect(once["countries:v3"]?["prop"] as? String == "catalog")
                    #expect(once["countries:v3"]?["expiresAt"] as? Int64 == 1_700_000_000_125)
                    #expect(props["catalog"] as? String == (visit == 1 ? nil : "catalog"))
                    if visit == 2 {
                        #expect(once["revision"] == nil)
                        #expect(props["revision"] == nil)
                    } else {
                        #expect(once["revision"]?["expiresAt"] is NSNull)
                        #expect(props["revision"] as? String == "revision")
                    }
                }
            }
            #expect(await loads.paths.filter { $0 == "catalog" }.count == 2)
            #expect(await loads.paths.filter { $0 == "revision" }.count == 2)
        }
    }

    @Test func deferredAndOptionalOncePropsShareCacheMetadataAcrossVisits() async throws {
        let loads = Loads()
        try await withApp(configure: { app in
            app.get("directory") { req in
                req.inertia.render("Directory", props: [
                    "teams.list": .defer { await loads.record("teams") }.group("directory").once(as: "teams"),
                    "roles": .optional { await loads.record("roles") }.once(),
                ])
            }
        }) { app in
            for visit in 0...2 {
                var headers: HTTPHeaders = ["X-Inertia": "true"]
                if visit > 0 { headers.add(name: "X-Inertia-Except-Once-Props", value: "teams,roles") }
                if visit == 2 {
                    headers.add(name: "X-Inertia-Partial-Component", value: "Directory")
                    headers.add(name: "X-Inertia-Partial-Data", value: "teams,roles")
                }
                try await app.testing().test(.GET, "/directory", headers: headers) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    let once = try #require(page["onceProps"] as? [String: [String: Any]])
                    #expect(once["teams"]?["prop"] as? String == "teams.list")
                    #expect(once["roles"]?["prop"] as? String == "roles")
                    if visit == 0 {
                        #expect(page["deferredProps"] as? [String: [String]] == ["directory": ["teams.list"]])
                    } else {
                        #expect(page["deferredProps"] == nil)
                    }
                    let props = try #require(page["props"] as? [String: Any])
                    #expect((props["teams"] as? [String: String])?["list"] == (visit == 2 ? "teams" : nil))
                    #expect(props["roles"] as? String == (visit == 2 ? "roles" : nil))
                }
                #expect(await loads.paths.sorted() == (visit == 2 ? ["roles", "teams"] : []))
            }
        }
    }

    @Test func aPartialValueOrRescuedFailureDoesNotAdvertiseACompleteOnceProp() async throws {
        try await withApp(configure: { app in
            app.get("account") { req in
                req.inertia.render("Account", props: [
                    "timezone": .once { ["name": "UTC", "offset": "0"] },
                    "region": .defer { throw Abort(.serviceUnavailable) }.rescue().once(),
                ])
            }
        }) { app in
            try await app.testing().test(.GET, "/account", headers: [
                "X-Inertia": "true", "X-Inertia-Partial-Component": "Account",
                "X-Inertia-Partial-Data": "timezone.name,region",
            ]) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                let props = try #require(page["props"] as? [String: Any])
                #expect(props["timezone"] as? [String: String] == ["name": "UTC"])
                #expect(page["rescuedProps"] as? [String] == ["region"])
                #expect(page["onceProps"] == nil)
            }
        }
    }
}
