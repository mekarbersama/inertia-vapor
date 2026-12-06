import Fluent
import Vapor

final class DemoUser: Model, Authenticatable, @unchecked Sendable {
    static let schema = "users"
    static let emailAddress = "test@example.com"

    @ID(custom: .id, generatedBy: .database)
    var id: Int?

    @Field(key: "name")
    var name: String

    @Field(key: "email")
    var email: String

    @Field(key: "password")
    var passwordHash: String

    struct Summary: Encodable, Sendable {
        let id: Int
        let name: String
        let email: String
    }

    func summary() throws -> Summary {
        try Summary(id: requireID(), name: name, email: email)
    }
}

struct CreateDemoUser: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(DemoUser.schema)
            .field("id", .int, .identifier(auto: true))
            .field("name", .string, .required)
            .field("email", .string, .required)
            .field("password", .string, .required)
            .unique(on: "email")
            .create()

        let user = DemoUser()
        user.name = "Test User"
        user.email = DemoUser.emailAddress
        user.passwordHash = try Bcrypt.hash("password")
        try await user.create(on: database)
    }

    func revert(on database: any Database) async throws {
        try await database.schema(DemoUser.schema).delete()
    }
}
