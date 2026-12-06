import Inertia
import Vapor

struct Events: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let events = routes.grouped("features", "events")
        for (slug, component) in [
            ("global-events", "GlobalEvents"), ("once-events", "OnceEvents"),
            ("visit-callbacks", "VisitCallbacks"), ("progress", "Progress"), ("location-event", "LocationEvent"),
        ] {
            events.inertia(.constant(slug), component: "Features/Events/" + component)
        }
        for (slug, message) in [
            ("global-events", "Action completed successfully!"),
            ("once-events", "One-shot action fired!"),
            ("visit-callbacks", "Visit callback action completed!"),
        ] {
            events.post(.constant(slug), "action") { request in
                try request.inertia.flash("message", message)
                return request.inertia.redirectBack(fallback: "/features/events/" + slug)
            }
        }
        events.get("progress", "slow") { request in
            try await Task.sleep(for: .seconds(2))
            return request.inertia.render("Features/Events/Progress")
        }
        events.get("location-event", "deploy") { request in
            let back = DemoVisit.previousURL(on: request, fallback: "/features/events/location-event")
            let response = request.inertia.location(back)
            if response.status == .conflict {
                response.headers.add(name: "X-Inertia-Version", value: "new-asset-version-hash")
            }
            return response
        }
    }
}
