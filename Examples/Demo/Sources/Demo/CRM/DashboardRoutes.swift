import Fluent
import Foundation
import Inertia
import Vapor

struct DashboardRoutes: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("dashboard", use: dashboard)
    }

    private func dashboard(_ request: Request) async throws -> Response {
        return try await request.inertia.render("Crm/Dashboard", props: [
            "totalContacts": .defer { try await Contact.query(on: $0.db).count() },
            "totalOrganizations": .defer { try await Organization.query(on: $0.db).count() },
            "recentNotesCount": .defer {
                let weekAgo = Date.now.addingTimeInterval(-7 * 86_400)
                return try await ContactNote.query(on: $0.db).filter(\.$createdAt >= weekAgo).count()
            },
            "recentActivity": .lazy { request in
                try await ContactNote.query(on: request.db)
                    .with(\.$contact) { $0.with(\.$organization) }
                    .with(\.$user)
                    .sort(\.$createdAt, .descending)
                    .sort(\.$id, .descending)
                    .limit(10)
                    .all()
                    .map { try $0.summary(includeContact: true) }
            },
        ]).encodeResponse(for: request)
    }
}
