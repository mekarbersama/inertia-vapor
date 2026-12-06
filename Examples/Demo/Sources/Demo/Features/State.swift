import Inertia
import Vapor

struct State: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let state = routes.grouped("features", "state")
        for (slug, component) in [("remember", "Remember"), ("flash-data", "FlashData"), ("shared-props", "SharedProps")] {
            state.inertia(.constant(slug), component: "Features/State/" + component)
        }
        state.post("flash-data") { try flash("This is a flash message from the server!", type: "success", on: $0) }
        state.post("flash-data", "error") { try flash("Something went wrong!", type: "error", on: $0) }
        state.post("flash-data", "warning") { try flash("Please check your input.", type: "warning", on: $0) }
    }

    private func flash(_ message: String, type: String, on request: Request) throws -> Response {
        try request.inertia.flash("message", message)
        try request.inertia.flash("type", type)
        return request.inertia.redirectBack(fallback: "/features/state/flash-data")
    }
}
