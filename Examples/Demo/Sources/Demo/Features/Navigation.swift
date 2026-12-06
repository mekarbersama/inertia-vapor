import Fluent
import Foundation
import Inertia
import Vapor

struct Navigation: RouteCollection {
    private static let path = "/features/navigation/"
    private static let query = HTTPMethod.RAW(value: "QUERY")

    func boot(routes: any RoutesBuilder) throws {
        let nav = routes.grouped("features", "navigation")
        nav.get("links", use: links)
        nav.on(Self.query, "links", use: links)
        for method in [HTTPMethod.POST, .PUT, .PATCH, .DELETE] {
            nav.on(method, "links", use: linksAction)
        }
        nav.get("preserve-state") { request async in
            page("PreserveState", [
                "serverCounter": .value(Int.random(in: 1...1000)),
                "timestamp": .value(DemoVisit.timestamp()),
            ], on: request)
        }
        nav.get("preserve-scroll") { request async in timed("PreserveScroll", on: request) }
        nav.get("view-transitions") { request async in page("ViewTransitions", on: request) }
        nav.get("history-management") { request async in
            request.inertia.encryptHistory()
            return page("HistoryManagement", [
                "visit": .value(request.query[Int.self, at: "visit"] ?? 0),
                "timestamp": .value(DemoVisit.timestamp()),
            ], on: request)
        }
        nav.post("history-management") { request in request.redirect(to: Self.path + "history-management") }
        nav.get("async-requests") { request async throws in
            if request.headers.first(name: "X-Inertia") == "true" { try await Task.sleep(for: .seconds(1)) }
            return timed("AsyncRequests", on: request)
        }
        nav.get("async-slow") { request async throws in
            try await Task.sleep(for: .seconds(delay(on: request)))
            return timed("AsyncRequests", on: request)
        }
        nav.get("manual-visits") { request async in
            page("ManualVisits", [
                "timestamp": .value(DemoVisit.timestamp()),
                "counter": .value(Int.random(in: 1...1000)),
            ], on: request)
        }
        nav.get("redirects") { request async in timed("Redirects", on: request) }
        nav.post("redirects", "back") { request in
            try request.inertia.flash("message", "Redirected back via redirect()->back()")
            return request.inertia.redirectBack(fallback: Self.path + "redirects")
        }
        nav.post("redirects", "to-route") { request in
            try request.inertia.flash("message", "Redirected via to_route()")
            return request.redirect(to: Self.path + "redirects")
        }
        nav.post("redirects", "external") { $0.inertia.location("https://cloud.laravel.com") }
        nav.get("scroll-management", use: scrollManagement)
        nav.get("instant-visits") { request async in
            page("InstantVisits", [
                "sourceTimestamp": .value(DemoVisit.timestamp()),
                "message": .value("This is the source page."),
            ], on: request)
        }
        nav.get("instant-visit-target", use: instantTarget)
        nav.get("query-visits", use: queryVisits)
        nav.on(Self.query, "query-visits", use: queryVisits)
        nav.get("url-fragments") { request async in timed("UrlFragments", on: request) }
        for method in [HTTPMethod.GET, .POST] {
            nav.on(method, "url-fragments", "redirect-hash") { request in
                request.redirect(to: Self.path + "url-fragments#server-section")
            }
        }
        nav.get("url-fragments", "preserve-redirect") { request async throws in
            try request.inertia.preserveFragment()
            return request.redirect(to: Self.path + "url-fragments/preserve-target")
        }
        nav.get("url-fragments", "preserve-target") { request async in
            page("UrlFragments", [
                "timestamp": .value(DemoVisit.timestamp()),
                "redirectedFrom": .value("preserveFragment redirect"),
            ], on: request)
        }
    }

    private func page(_ component: String, _ props: InertiaProps = [:], on request: Request) -> InertiaResponse {
        request.inertia.render("Features/Navigation/" + component, props: props)
    }

    private func timed(_ component: String, on request: Request) -> InertiaResponse {
        page(component, ["timestamp": .value(DemoVisit.timestamp())], on: request)
    }

    private func links(_ request: Request) async throws -> InertiaResponse {
        timed("Links", on: request)
    }

    private func linksAction(_ request: Request) async throws -> Response {
        let time = String(DemoVisit.timestamp().suffix(8))
        try request.inertia.flash("message", "\(request.method.rawValue) request received at \(time)")
        return request.inertia.redirectBack(fallback: Self.path + "links")
    }

    private func delay(on request: Request) -> Int {
        min(5, max(0, request.query[Int.self, at: "delay"] ?? 2))
    }

    private func instantTarget(_ request: Request) async throws -> InertiaResponse {
        struct Item: Encodable, Sendable { let id: Int; let name: String }
        try await Task.sleep(for: .seconds(delay(on: request)))
        return page("InstantVisitTarget", [
            "greeting": .value("Hello from the server!"),
            "serverTimestamp": .value(DemoVisit.timestamp()),
            "items": .value(["A", "B", "C"].enumerated().map { index, letter in
                Item(id: index + 1, name: "Server Item \(letter)")
            }),
        ], on: request)
    }

    private func scrollManagement(_ request: Request) async throws -> InertiaResponse {
        struct Item: Encodable, Sendable { let id: Int; let title: String; let description: String }
        let descriptions = [
            "The latest notes are ready to review.",
            "Review the recent updates and follow up with your contacts.",
            "Explore the organization and keep its contact details current.",
        ]
        let items = (1...50).map {
            Item(id: $0, title: "Item #\($0)", description: descriptions[($0 - 1) % descriptions.count])
        }
        return page("ScrollManagement", [
            "timestamp": .value(DemoVisit.timestamp()),
            "items": .value(items),
        ], on: request)
    }

    private struct QueryInput: Decodable {
        let search: String?
        let organizations: [Int]?
        let favorites: Bool?
    }

    private struct QueryFilters: Encodable, Sendable {
        let search: String
        let organizations: [Int]
        let favorites: Bool

        func contacts(on database: any Database) -> QueryBuilder<Contact> {
            let contacts = Contact.search(search, on: database)
            if !organizations.isEmpty { contacts.filter(\.$organization.$id ~~ organizations) }
            if favorites { contacts.filter(\.$isFavorite == true) }
            return contacts
        }
    }

    private struct QueryContact: Encodable, Sendable {
        let id: Int
        let name: String
        let organization: String?
        let isFavorite: Bool
    }

    private struct LastRequest: Encodable, Sendable {
        let method: String
        let body: String?
        let at: String

        private enum CodingKeys: String, CodingKey { case method, body, at }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(method, forKey: .method)
            try values.encode(body, forKey: .body)
            try values.encode(at, forKey: .at)
        }
    }

    private func queryVisits(_ request: Request) async throws -> InertiaResponse {
        struct OrganizationItem: Encodable, Sendable { let id: Int; let name: String }

        let body = request.body.string.flatMap { $0.isEmpty ? nil : $0 }
        let input = try request.method.rawValue == "QUERY" && body != nil
            ? request.content.decode(QueryInput.self)
            : request.query.decode(QueryInput.self)
        let filters = QueryFilters(
            search: input.search ?? "",
            organizations: input.organizations ?? [],
            favorites: input.favorites ?? false
        )
        let time = Date.now.ISO8601Format(.iso8601.time(includingFractionalSeconds: true))
        return page("QueryVisits", [
            "filters": .value(filters),
            "organizations": .lazy { request in
                try await Organization.query(on: request.db).sort(\.$name).all().map {
                    try OrganizationItem(id: $0.requireID(), name: $0.name)
                }
            },
            "contacts": .lazy { request in
                try await filters.contacts(on: request.db).with(\.$organization).sort(\.$lastName)
                    .sort(\.$id).limit(8).all().map {
                        try QueryContact(
                            id: $0.requireID(),
                            name: "\($0.firstName) \($0.lastName)",
                            organization: $0.organization?.name,
                            isFavorite: $0.isFavorite
                        )
                    }
            },
            "matches": .defer { request in try await filters.contacts(on: request.db).count() },
            "lastRequest": .value(LastRequest(method: request.method.rawValue, body: body, at: time)),
        ], on: request)
    }
}
