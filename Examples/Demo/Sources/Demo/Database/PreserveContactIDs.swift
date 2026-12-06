import Fluent
import FluentSQLiteDriver
import Vapor

struct PreserveContactIDs: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.transaction { database in
            let sql = try Self.sqlite(database)
            try await sql.raw("""
                CREATE TABLE demo_contact_sequence (
                    id INTEGER PRIMARY KEY CHECK (id = 1), high_water INTEGER NOT NULL
                )
                """).run()
            try await sql.raw("""
                INSERT INTO demo_contact_sequence (id, high_water)
                SELECT 1, COALESCE(MAX(id), 0) FROM contacts
                """).run()
            try await sql.raw("""
                CREATE TRIGGER demo_contact_sequence_insert AFTER INSERT ON contacts
                BEGIN
                    UPDATE demo_contact_sequence SET high_water = MAX(high_water, NEW.id) WHERE id = 1;
                END
                """).run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.transaction { database in
            let sql = try Self.sqlite(database)
            try await sql.raw("DROP TRIGGER demo_contact_sequence_insert").run()
            try await sql.raw("DROP TABLE demo_contact_sequence").run()
        }
    }

    static func next(on database: any Database) async throws -> Int {
        guard let row = try await sqlite(database).raw("""
            UPDATE demo_contact_sequence SET high_water = high_water + 1 WHERE id = 1 RETURNING high_water
            """).first() else {
            throw Abort(.internalServerError, reason: "The demo contact sequence has not been initialized.")
        }
        return try row.decode(column: "high_water", as: Int.self)
    }

    private static func sqlite(_ database: any Database) throws -> any SQLDatabase {
        guard let sql = database as? any SQLDatabase else { throw Abort(.internalServerError) }
        return sql
    }
}
