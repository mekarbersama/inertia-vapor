import Fluent
import Foundation

final class ContactNote: Model, @unchecked Sendable {
    static let schema = "notes"

    @ID(custom: .id, generatedBy: .database)
    var id: Int?

    @Field(key: "body")
    var body: String

    @Parent(key: "contact_id")
    var contact: Contact

    @Parent(key: "user_id")
    var user: DemoUser

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    var updatedAt: Date?

    struct Summary: Encodable, Sendable {
        let id: Int
        let body: String
        let contact: Contact.Summary?
        let user: DemoUser.Summary
        let created_at: String
    }

    func summary(includeContact: Bool = false) throws -> Summary {
        try Summary(
            id: requireID(),
            body: body,
            contact: includeContact ? contact.summary() : nil,
            user: user.summary(),
            created_at: (createdAt ?? .distantPast).ISO8601Format()
        )
    }
}
