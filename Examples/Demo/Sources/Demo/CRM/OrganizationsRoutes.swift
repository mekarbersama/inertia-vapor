import Fluent
import Foundation
import Inertia
import Vapor

struct OrganizationsRoutes: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let organizations = routes.grouped("organizations")
        organizations.get(use: index)
        organizations.get(":organization", use: show)
        organizations.put(":organization", use: update)
        organizations.patch(":organization", use: update)
    }

    private struct Page: Encodable, Sendable {
        struct Link: Encodable, Sendable {
            let url: String?
            let label: String
            let active: Bool
        }

        struct Meta: Encodable, Sendable {
            let current_page: Int
            let last_page: Int
            let per_page: Int
            let total: Int
            let links: [Link]
        }

        let data: [Organization.Summary]
        let meta: Meta
    }

    private func index(_ request: Request) async throws -> Response {
        let search = request.query[String.self, at: "search"] ?? ""
        return try await request.inertia.render("Organizations/Index", props: [
            "organizations": .lazy { try await organizationPage(search: search, on: $0) },
            "filters": .value(["search": search]),
        ]).encodeResponse(for: request)
    }

    private func organizationPage(search: String, on request: Request) async throws -> Page {
        let query = Organization.query(on: request.db)
        if !search.isEmpty { query.filter(\.$name ~~ search) }
        let total = try await query.count()
        let perPage = 20
        let last = max(1, (total + perPage - 1) / perPage)
        let current = min(last, max(1, request.query[Int.self, at: "page"] ?? 1))
        let organizations = try await query.sort(\.$name).sort(\.$id)
            .offset((current - 1) * perPage).limit(perPage).all()
        var data: [Organization.Summary] = []
        for organization in organizations {
            data.append(try await summary(organization, on: request.db))
        }

        func pageURL(_ page: Int) -> String {
            ContactPages.pageURL(on: request, name: "page", value: String(page))
        }
        let links: [Page.Link] = [.init(url: current > 1 ? pageURL(current - 1) : nil, label: "&laquo; Previous", active: false)]
            + (1...last).map { .init(url: pageURL($0), label: String($0), active: $0 == current) }
            + [.init(url: current < last ? pageURL(current + 1) : nil, label: "Next &raquo;", active: false)]
        return Page(
            data: data,
            meta: .init(current_page: current, last_page: last, per_page: perPage, total: total, links: links)
        )
    }

    private func show(_ request: Request) async throws -> Response {
        let organization = try await loadOrganization(on: request)
        let id = try organization.requireID()
        return try await request.inertia.render("Organizations/Show", props: [
            "organization": .lazy { request in try await summary(organization, on: request.db) },
            "contacts": .scroll { request in
                let contacts = Contact.query(on: request.db).filter(\.$organization.$id == id)
                return try await ContactPages.load(contacts, on: request)
            },
        ]).encodeResponse(for: request)
    }

    private func update(_ request: Request) async throws -> Response {
        struct Input: Decodable { let name: String? }

        let organization = try await loadOrganization(on: request)
        let path = try "/organizations/\(organization.requireID())"
        let input = try request.content.decode(Input.self)
        let name = input.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var errors: [String: String] = [:]
        if name.isEmpty {
            errors["name"] = "The name field is required."
        } else if name.unicodeScalars.count > 255 {
            errors["name"] = "The name field must not be greater than 255 characters."
        }
        if let response = try await request.validateForm(errors, fallback: path) { return response }

        organization.name = name
        try await organization.update(on: request.db)
        try request.inertia.flash("message", "Organization updated.")
        return request.inertia.redirectBack(fallback: path)
    }

    private func loadOrganization(on request: Request) async throws -> Organization {
        guard let id = request.parameters.get("organization", as: Int.self),
              let organization = try await Organization.find(id, on: request.db)
        else { throw Abort(.notFound) }
        return organization
    }

    private func summary(_ organization: Organization, on database: any Database) async throws -> Organization.Summary {
        let count = try await Contact.query(on: database).filter(\.$organization.$id == organization.requireID()).count()
        return try organization.summary(contactsCount: count)
    }
}
