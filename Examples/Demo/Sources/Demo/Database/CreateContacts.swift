import Fluent

struct CreateContacts: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.transaction { database in
            try await database.schema(Organization.schema)
                .field("id", .int, .identifier(auto: true))
                .field("name", .string, .required)
                .field("created_at", .datetime)
                .field("updated_at", .datetime)
                .create()

            try await database.schema(Contact.schema)
                .field("id", .int, .identifier(auto: true))
                .field("first_name", .string, .required)
                .field("last_name", .string, .required)
                .field("email", .string)
                .field("phone", .string)
                .field("organization_id", .int, .references(Organization.schema, "id", onDelete: .setNull))
                .field("is_favorite", .bool, .required)
                .field("created_at", .datetime)
                .field("updated_at", .datetime)
                .create()

            try await Self.seed(on: database)
        }
    }

    static func seed(
        on database: any Database, firstOrganizationID: Int? = nil, firstContactID: Int? = nil
    ) async throws {
        let organization = Organization()
        organization.id = firstOrganizationID
        organization.name = "Acme Corp"
        try await organization.create(on: database)
        let id = try organization.requireID()

        for (first, last, email) in [
            ("Alice", "Wonder", "alice@example.com"),
            ("Bob", "Baker", "bob@example.com"),
        ] {
            let contact = Contact()
            if first == "Alice" { contact.id = firstContactID }
            contact.firstName = first
            contact.lastName = last
            contact.email = email
            contact.$organization.id = id
            contact.isFavorite = false
            try await contact.create(on: database)
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(Contact.schema).delete()
        try await database.schema(Organization.schema).delete()
    }
}
