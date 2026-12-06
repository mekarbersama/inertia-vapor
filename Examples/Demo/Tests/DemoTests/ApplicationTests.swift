@testable import Demo
import Inertia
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

private struct LiveMetadataGateway: Client {
    let eventLoop: any EventLoop

    func delegating(to eventLoop: any EventLoop) -> any Client { Self(eventLoop: eventLoop) }

    func send(_ request: ClientRequest) -> EventLoopFuture<ClientResponse> {
        eventLoop.makeCompletedFuture {
            struct Page: Decodable {
                struct LiveProp: Decodable { let throttle: Int? }
                let liveProps: [String: LiveProp]
            }
            let page = try request.content.decode(Page.self)
            #expect(page.liveProps["slowTicks"]?.throttle == 3000)
            return ClientResponse(status: .ok, headers: ["Content-Type": "application/json"], body: .init(string:
                #"{"head":[],"body":"<div id=\"app\">Live votes</div>"}"#
            ))
        }
    }
}

@Test func showcaseSendsLiveListenersToTheSSRServer() async throws {
    try await withDemo { app in
        var headers = try await login(app)
        headers.remove(name: "X-Inertia")
        app.inertia.ssr = .init(throwOnError: true)
        app.clients.use { LiveMetadataGateway(eventLoop: $0.eventLoopGroup.next()) }
        let result = try await app.testing().sendRequest(.GET, "/features/data-loading/live-props", headers: headers)
        #expect(result.status == .ok)
        #expect(result.body.string.contains("Live votes"))
    }
}
