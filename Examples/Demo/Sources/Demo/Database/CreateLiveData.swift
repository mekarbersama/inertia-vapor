import Fluent

struct CreateLiveData: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.transaction { database in
            try await database.schema("live_votes")
                .field("visitor", .string, .identifier(auto: false))
                .field("framework", .string, .required)
                .create()
            try await database.schema("live_reactions")
                .field("id", .int, .identifier(auto: true))
                .field("reaction", .string, .required)
                .create()
            try await database.schema("live_ticks")
                .field("id", .int, .identifier(auto: true))
                .create()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.transaction { database in
            for table in ["live_ticks", "live_reactions", "live_votes"] {
                try await database.schema(table).delete()
            }
        }
    }
}
