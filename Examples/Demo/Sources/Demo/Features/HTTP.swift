import Foundation
import Inertia
import Vapor

struct HTTP: RouteCollection {
    private struct GreetingRequest: Content {
        let name: String?
    }

    private struct Greeting: Content {
        let message: String
        let timestamp: String
    }

    func boot(routes: any RoutesBuilder) throws {
        let http = routes.grouped("features", "http", "use-http")
        http.inertia(component: "Features/Http/UseHttp")
        http.post("api") { request -> Greeting in
            let name = try request.content.decode(GreetingRequest.self).name ?? "World"
            return Greeting(message: "Hello, \(name)!", timestamp: Date.now.ISO8601Format(.iso8601.time(includingFractionalSeconds: true)))
        }
    }
}
