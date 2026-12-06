import Fluent
import Foundation
import Inertia
import Vapor

struct ContactsRoutes: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let contacts = routes.grouped("contacts")
        contacts.get(use: index)
        contacts.get("create", use: create)
        contacts.post(use: store)
        contacts.get(":contact", use: show)
        contacts.get(":contact", "edit", use: edit)
        contacts.put(":contact", use: update)
        contacts.patch(":contact", use: update)
        contacts.delete(":contact", use: destroy)
        contacts.post(":contact", "favorite", use: favorite)
        contacts.post(":contact", "notes", use: addNote)
    }

    private struct Filters: Encodable, Sendable {
        let search: String
        let favorite: Bool
    }

    private func index(_ request: Request) async throws -> Response {
        let filters = Filters(
            search: request.query[String.self, at: "search"] ?? "",
            favorite: ["true", "1", "on", "yes"].contains(request.query[String.self, at: "favorite"]?.lowercased() ?? "")
        )
        return try await request.inertia.render("Contacts/Index", props: [
            "contacts": .scroll { request in
                let contacts = Contact.search(filters.search, on: request.db)
                if filters.favorite { contacts.filter(\.$isFavorite == true) }
                return try await ContactPages.load(contacts, on: request)
            },
            "filters": .value(filters),
        ]).encodeResponse(for: request)
    }

    private func create(_ request: Request) async throws -> Response {
        try await request.inertia.render("Contacts/Create", props: [
            "organizations": .lazy { try await organizations(on: $0) },
        ]).encodeResponse(for: request)
    }

    private func store(_ request: Request) async throws -> Response {
        let form = try request.content.decode(ContactForm.self)
        let errors = try await form.errors(on: request.db)
        if let response = try await request.validateForm(errors, fallback: "/contacts/create") { return response }
        let id = try await request.db.transaction { database in
            let contact = Contact()
            contact.id = try await PreserveContactIDs.next(on: database)
            form.apply(to: contact)
            contact.isFavorite = false
            try await contact.create(on: database)
            return try contact.requireID()
        }
        try request.inertia.flash("message", "Contact created.")
        return request.redirect(to: "/contacts/\(id)")
    }

    private func show(_ request: Request) async throws -> Response {
        let contact = try await loadContact(on: request)
        let contactID = try contact.requireID()
        return try await request.inertia.render("Contacts/Show", props: [
            "contact": .value(contact.summary()),
            "notes": .defer { request in
                try await ContactNote.query(on: request.db)
                    .filter(\.$contact.$id == contactID)
                    .with(\.$user)
                    .sort(\.$createdAt, .descending)
                    .sort(\.$id, .descending)
                    .all()
                    .map { try $0.summary() }
            },
        ]).encodeResponse(for: request)
    }

    private func edit(_ request: Request) async throws -> Response {
        let contact = try await loadContact(on: request, withOrganization: false)
        return try await request.inertia.render("Contacts/Edit", props: [
            "contact": .lazy { request in
                try await contact.$organization.load(on: request.db)
                return try contact.summary()
            },
            "organizations": .lazy { try await organizations(on: $0) },
        ]).encodeResponse(for: request)
    }

    private func update(_ request: Request) async throws -> Response {
        let contact = try await loadContact(on: request)
        let path = try "/contacts/\(contact.requireID())"
        let form = try request.content.decode(ContactForm.self)
        let errors = try await form.errors(on: request.db)
        if let response = try await request.validateForm(errors, fallback: path + "/edit") { return response }

        form.apply(to: contact)
        try await contact.update(on: request.db)
        try request.inertia.flash("message", "Contact updated.")
        return request.redirect(to: path)
    }

    private func destroy(_ request: Request) async throws -> Response {
        let contact = try await loadContact(on: request)
        try await contact.delete(on: request.db)
        try request.inertia.flash("message", "Contact deleted.")
        return request.redirect(to: "/contacts")
    }

    private func favorite(_ request: Request) async throws -> Response {
        guard let contactID = request.parameters.get("contact", as: Int.self) else { throw Abort(.notFound) }
        let isFavorite = try await Contact.toggleFavorite(contactID, on: request.db)
        try request.inertia.flash("message", isFavorite ? "Added to favorites." : "Removed from favorites.")
        return request.inertia.redirectBack(fallback: "/contacts/\(contactID)")
    }

    private func addNote(_ request: Request) async throws -> Response {
        struct Input: Decodable { let body: String? }

        let contact = try await loadContact(on: request)
        let contactID = try contact.requireID()
        let path = "/contacts/\(contactID)"
        let input = try request.content.decode(Input.self)
        let body = input.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let errors = body.isEmpty ? ["body": "The body field is required."] : [:]
        if let response = try await request.validateForm(errors, fallback: path) { return response }
        let user = try request.auth.require(DemoUser.self)
        let note = ContactNote()
        note.body = body
        note.$contact.id = contactID
        note.$user.id = try user.requireID()
        try await note.create(on: request.db)
        try request.inertia.flash("message", "Note added.")
        return request.inertia.redirectBack(fallback: path)
    }

    private func loadContact(on request: Request, withOrganization: Bool = true) async throws -> Contact {
        guard let id = request.parameters.get("contact", as: Int.self) else { throw Abort(.notFound) }
        let query = Contact.query(on: request.db).filter(\.$id == id)
        if withOrganization { query.with(\.$organization) }
        guard let contact = try await query.first() else { throw Abort(.notFound) }
        return contact
    }

    private func organizations(on request: Request) async throws -> [Organization.Summary] {
        try await Organization.query(on: request.db).sort(\.$name).all().map { try $0.summary() }
    }
}
