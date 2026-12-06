@testable import Demo
import InertiaTesting
import Testing
import VaporTesting

@Test func loginDocumentIncludesViteAndHydrationPage() async throws {
    try await withDemo { app in
        let result = try await app.testing().sendRequest(.GET, "/login")
        #expect(result.status == .ok)
        #expect(result.body.string.contains("http://localhost:5173/@vite/client"))
        result.assertInertia { $0.component("Auth/Login") }
    }
}

@Test func liveShowcaseExposesEchoListenersOnInitialAndInertiaVisits() async throws {
    try await withDemo { app in
        var headers = try await login(app)
        for initial in [false, true] {
            if initial { headers.remove(name: "X-Inertia") }
            let result = try await app.testing().sendRequest(.GET, "/features/data-loading/live-props", headers: headers)
            try result.assertInertia { page in
                page.component("Features/DataLoading/LiveProps")
                let event = try page.decode([String].self, at: "liveProps.votes.listeners.0.events")
                let throttle = try page.decode(Int.self, at: "liveProps.slowTicks.throttle")
                #expect(event == ["App\\Events\\VoteCast"])
                #expect(throttle == 3000)
            }
        }
    }
}
