import Fluent
import Foundation
import Vapor

final class Organization: Model, @unchecked Sendable {
    static let schema = "organizations"

    @ID(custom: .id, generatedBy: .database)
    var id: Int?

    @Field(key: "name")
    var name: String

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    var updatedAt: Date?

    struct Summary: Encodable, Sendable {
        let id: Int
        let name: String
        let contacts_count: Int?
        let created_at: String?
    }

    func summary(contactsCount: Int? = nil) throws -> Summary {
        try Summary(id: requireID(), name: name, contacts_count: contactsCount, created_at: createdAt?.ISO8601Format())
    }
}

final class Contact: Model, @unchecked Sendable {
    static let schema = "contacts"

    @ID(custom: .id, generatedBy: .database)
    var id: Int?

    @Field(key: "first_name")
    var firstName: String

    @Field(key: "last_name")
    var lastName: String

    @OptionalField(key: "email")
    var email: String?

    @OptionalField(key: "phone")
    var phone: String?

    @OptionalParent(key: "organization_id")
    var organization: Organization?

    @Field(key: "is_favorite")
    var isFavorite: Bool

    // SQLite stores this ordering key as a REAL. Decode its exact Unix value for pagination.
    @Timestamp(key: "created_at", on: .create, format: .unix)
    var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    var updatedAt: Date?

    struct Summary: Encodable, Sendable {
        let id: Int
        let first_name: String
        let last_name: String
        let email: String?
        let phone: String?
        let organization: Organization.Summary?
        let is_favorite: Bool
        let created_at: String?

        private enum CodingKeys: String, CodingKey {
            case id, first_name, last_name, email, phone, organization, is_favorite, created_at
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(first_name, forKey: .first_name)
            try container.encode(last_name, forKey: .last_name)
            try container.encode(email, forKey: .email)
            try container.encode(phone, forKey: .phone)
            try container.encode(organization, forKey: .organization)
            try container.encode(is_favorite, forKey: .is_favorite)
            try container.encode(created_at, forKey: .created_at)
        }
    }

    static func search(_ search: String, on database: any Database) -> QueryBuilder<Contact> {
        let contacts = query(on: database)
        if !search.isEmpty {
            contacts.group(.or) {
                $0.filter(\.$firstName ~~ search)
                    .filter(\.$lastName ~~ search)
                    .filter(\.$email ~~ search)
            }
        }
        return contacts
    }

    static func toggleFavorite(_ id: Int, on database: any Database) async throws -> Bool {
        try await database.transaction { database in
            guard let contact = try await Contact.find(id, on: database) else { throw Abort(.notFound) }
            contact.isFavorite.toggle()
            try await contact.update(on: database)
            return contact.isFavorite
        }
    }

    func summary() throws -> Summary {
        try Summary(
            id: requireID(),
            first_name: firstName,
            last_name: lastName,
            email: email,
            phone: phone,
            organization: organization?.summary(),
            is_favorite: isFavorite,
            created_at: createdAt?.ISO8601Format()
        )
    }
}
