import Fluent
import FluentSQLiteDriver
import Vapor

enum LiveData {
    static let frameworks = ["vue", "react", "svelte"]
    static let reactions = ["thumbsUp", "party", "heart", "rocket"]

    private struct Count: Decodable {
        let name: String
        let count: Int
    }

    static func votes(on database: any Database) async throws -> [String: Int] {
        try await counts(table: "live_votes", field: "framework", values: frameworks, on: database)
    }

    static func reactions(on database: any Database) async throws -> [String: Int] {
        try await counts(table: "live_reactions", field: "reaction", values: reactions, on: database)
    }

    static func vote(of visitor: String, on database: any Database) async throws -> String? {
        try await sqlite(database)
            .raw("SELECT framework FROM live_votes WHERE visitor = \(bind: visitor)")
            .first()?.decode(column: "framework", as: String.self)
    }

    static func vote(_ framework: String, visitor: String, on database: any Database) async throws -> Bool {
        try await sqlite(database).raw("""
            INSERT INTO live_votes (visitor, framework) VALUES (\(bind: visitor), \(bind: framework))
            ON CONFLICT(visitor) DO UPDATE SET framework = excluded.framework
            WHERE live_votes.framework <> excluded.framework
            RETURNING framework
            """).first() != nil
    }

    static func addReaction(
        _ reaction: String, on database: any Database
    ) async throws -> ([String: Int], DemoReset.Marker) {
        try await database.transaction { database in
            try await sqlite(database).raw("INSERT INTO live_reactions (reaction) VALUES (\(bind: reaction))").run()
            return try await (reactions(on: database), DemoReset.marker(on: database))
        }
    }

    static func ticks(on database: any Database) async throws -> Int {
        try await sqlite(database).raw("SELECT COUNT(*) AS count FROM live_ticks").first()?
            .decode(column: "count", as: Int.self) ?? 0
    }

    static func tick(on database: any Database, marker: DemoReset.Marker) async throws -> Bool {
        try await sqlite(database).raw("""
            INSERT INTO live_ticks (id)
            SELECT NULL WHERE EXISTS (SELECT 1 FROM organizations WHERE id = \(bind: marker.id))
            RETURNING id
            """).first() != nil
    }

    private static func counts(
        table: String, field: String, values: [String], on database: any Database
    ) async throws -> [String: Int] {
        let found = try await sqlite(database).raw("""
            SELECT \(ident: field) AS name, COUNT(*) AS count FROM \(ident: table) GROUP BY \(ident: field)
            """).all(decoding: Count.self)
        return Dictionary(uniqueKeysWithValues: values.map { ($0, 0) })
            .merging(found.map { ($0.name, $0.count) }) { _, count in count }
    }

    private static func sqlite(_ database: any Database) throws -> any SQLDatabase {
        guard let sqlite = database as? any SQLDatabase else { throw Abort(.internalServerError) }
        return sqlite
    }
}
