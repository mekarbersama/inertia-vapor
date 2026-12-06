import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct PartialReloadTests {
    private actor Counts {
        var values: [String: Int] = [:]
        func load(_ key: String) -> Int {
            values[key, default: 0] += 1
            return values[key]!
        }
    }

    @Test func evaluatesOnlySelectedClosuresAndAlwaysProps() async throws {
        let counts = Counts()
        try await withApp(configure: { app in
            app.inertia.share(["site": .value("store")])
            app.get("reports") { req in
                req.inertia.render("Reports", props: [
                    "slow": .lazy { _ in await counts.load("slow") },
                    "details": .optional { _ in await counts.load("details") },
                    "counter": .always { _ in await counts.load("counter") },
                ])
            }
        }) { app in
            let cases: [(String, String?, String?, [String: Int])] = [
                ("Other", "details", nil, ["slow": 1, "counter": 1]),
                ("Reports", "details", "counter", ["details": 1, "counter": 2]),
                ("Reports", nil, "slow", ["counter": 3]),
                ("Reports", "slow", "slow", ["counter": 4]),
            ]
            for (component, only, except, expected) in cases {
                var headers: HTTPHeaders = ["X-Inertia": "true", "X-Inertia-Partial-Component": component]
                if let only { headers.add(name: "X-Inertia-Partial-Data", value: only) }
                if let except { headers.add(name: "X-Inertia-Partial-Except", value: except) }
                try await app.testing().test(.GET, "/reports", headers: headers) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    let props = try #require(page["props"] as? [String: Any])
                    #expect(props["slow"] as? Int == expected["slow"])
                    #expect(props["details"] as? Int == expected["details"])
                    #expect(props["counter"] as? Int == expected["counter"])
                    #expect(page["sharedProps"] as? [String] == ["site"])
                }
            }
            #expect(await counts.values == ["slow": 1, "details": 1, "counter": 4])
        }
    }

    @Test func dotPathsFilterStructsAndNestedPropDictionaries() async throws {
        struct Settings: Encodable {
            let display = ["theme": "dark", "width": "wide"]
            let internalID = 42
        }
        let counts = Counts()
        try await withApp(configure: { app in
            app.get("account") { req in
                req.inertia.render("Account", props: [
                    "settings": .value(Settings()),
                    "profile": .object([
                        "name": .value("Joe"),
                        "contact": .object([
                            "email": .optional { await counts.load("email") },
                            "phone": .lazy { await counts.load("phone") },
                        ]),
                    ]),
                ])
            }
        }) { app in
            let headers: HTTPHeaders = ["X-Inertia": "true", "X-Inertia-Partial-Component": "Account",
                "X-Inertia-Partial-Data": "settings.display, profile.contact.email",
                "X-Inertia-Partial-Except": "settings.display.width"]
            try await app.testing().test(.GET, "/account", headers: headers) { res async throws in
                let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                let props = try #require(page["props"] as? [String: Any])
                #expect(props["settings"] as? [String: [String: String]] == ["display": ["theme": "dark"]])
                #expect(props["profile"] as? [String: [String: Int]] == ["contact": ["email": 1]])
            }
            #expect(await counts.values == ["email": 1])
        }
    }
}
