import Fluent

struct ExpandCRM: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.transaction { database in
            try await database.schema(ContactNote.schema)
                .field("id", .int, .identifier(auto: true))
                .field("body", .string, .required)
                .field("contact_id", .int, .required, .references(Contact.schema, "id", onDelete: .cascade))
                .field("user_id", .int, .required, .references(DemoUser.schema, "id", onDelete: .cascade))
                .field("created_at", .datetime)
                .field("updated_at", .datetime)
                .create()

            try await Self.seed(on: database)
        }
    }

    static func seed(on database: any Database) async throws {
        let globex = Organization()
        globex.name = "Globex Corp"
        try await globex.create(on: database)
        let globexID = try globex.requireID()

        let names = [
            "Amelia", "Avery", "Cameron", "Casey", "Charlie", "Dakota", "Drew", "Elliot",
            "Emery", "Finley", "Frankie", "Harper", "Hayden", "Jesse", "Jordan", "Julian",
            "Kai", "Kendall", "Lane", "Logan", "Micah", "Morgan", "Parker", "Quinn",
            "Reese", "Riley", "Robin", "Rowan", "Sam", "Skyler", "Taylor", "Wren",
        ]
        for (index, firstName) in names.enumerated() {
            let contact = Contact()
            contact.firstName = firstName
            contact.lastName = index.isMultiple(of: 2) ? "Reed" : "Sullivan"
            contact.email = "\(firstName.lowercased())@example.com"
            contact.$organization.id = globexID
            contact.isFavorite = index.isMultiple(of: 5)
            try await contact.create(on: database)
        }

        let john = Contact()
        john.firstName = "John"
        john.lastName = "Doe"
        john.email = "john@example.com"
        john.$organization.id = try await Organization.query(on: database).sort(\.$id).first()?.requireID()
        john.isFavorite = false
        try await john.create(on: database)

        if let alice = try await Contact.query(on: database).filter(\.$email == "alice@example.com").first(),
           let user = try await DemoUser.query(on: database).filter(\.$email == DemoUser.emailAddress).first() {
            let note = ContactNote()
            note.body = "Dashboard test note"
            note.$contact.id = try alice.requireID()
            note.$user.id = try user.requireID()
            try await note.create(on: database)
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ContactNote.schema).delete()
    }
}
