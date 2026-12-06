import Fluent
import FluentSQLiteDriver
import Foundation
import Vapor

struct DemoReset: AsyncCommand {
    struct Signature: CommandSignature {}
    let signature = Signature()
    let help = "Replace CRM and live demo data while keeping sessions."

    struct Marker: Sendable {
        let id: Int
        let timestamp: String
    }

    static func marker(on database: any Database) async throws -> Marker {
        guard let organization = try await Organization.query(on: database).sort(\.$id).first(),
              let createdAt = organization.createdAt else {
            throw Abort(.internalServerError, reason: "Demo organizations have not been seeded.")
        }
        return try .init(
            id: organization.requireID(),
            timestamp: createdAt.ISO8601Format(.iso8601.time(includingFractionalSeconds: true))
        )
    }

    func run(using context: CommandContext, signature: Signature) async throws {
        try await context.application.db.transaction { database in
            guard let sqlite = database as? any SQLDatabase else { throw Abort(.internalServerError) }
            try await sqlite.raw("DELETE FROM live_ticks").run()
            let lastOrganization = try await Organization.query(on: database).max(\.$id) ?? 0
            let firstContact = try await PreserveContactIDs.next(on: database)
            for table in ["notes", "contacts", "organizations", "live_votes", "live_reactions"] {
                try await sqlite.raw("DELETE FROM \(ident: table)").run()
            }
            try await DemoUser.query(on: database).filter(\.$email != DemoUser.emailAddress).delete()
            try await CreateContacts.seed(
                on: database, firstOrganizationID: lastOrganization + 1, firstContactID: firstContact
            )
            try await ExpandCRM.seed(on: database)
        }
        context.console.success("Demo data reset.")
    }
}
