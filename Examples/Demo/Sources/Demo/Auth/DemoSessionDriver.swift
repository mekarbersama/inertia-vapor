import Fluent
import FluentSQLiteDriver
import Vapor

struct DemoSessionDriver: SessionDriver {
    private struct Original: StorageKey {
        typealias Value = SessionData
    }

    private struct Replaced: StorageKey {
        typealias Value = Bool
    }

    let fluent: any SessionDriver

    func createSession(_ data: SessionData, for request: Request) -> EventLoopFuture<SessionID> {
        fluent.createSession(data, for: request)
    }

    func readSession(_ id: SessionID, for request: Request) -> EventLoopFuture<SessionData?> {
        fluent.readSession(id, for: request).map { data in
            request.storage[Original.self] = data
            return data
        }
    }

    func updateSession(_ id: SessionID, to data: SessionData, for request: Request) -> EventLoopFuture<SessionID> {
        let original = request.storage[Original.self] ?? .init()
        let changes = data.snapshot.filter { original[$0.key] != $0.value }
        let removals = original.snapshot.keys.filter { data[$0] == nil }

        return request.eventLoop.makeFutureWithTask {
            try await request.db.transaction { database in
                guard let sql = database as? any SQLDatabase else { throw Abort(.internalServerError) }
                // Take SQLite's write lock before reading the latest snapshot.
                try await sql.raw("""
                    UPDATE \(ident: SessionRecord.schema) SET data = data WHERE key = \(bind: id.string)
                    """).run()
                guard let record = try await SessionRecord.query(on: database).filter(\.$key == id).first() else {
                    request.storage[Replaced.self] = true
                    return id
                }

                var merged = record.data
                for (key, value) in changes {
                    if key == DemoSession.lastActivity,
                       let current = merged[key].flatMap(Double.init), let incoming = Double(value), current > incoming {
                        continue
                    }
                    merged[key] = value
                }
                for key in removals where merged[key] == original[key] {
                    merged[key] = nil
                }
                if merged.snapshot != record.data.snapshot {
                    record.data = merged
                    try await record.update(on: database)
                }
                return id
            }
        }
    }

    func deleteSession(_ id: SessionID, for request: Request) -> EventLoopFuture<Void> {
        fluent.deleteSession(id, for: request)
    }

    static func wasReplaced(on request: Request) -> Bool {
        request.storage[Replaced.self] == true
    }
}
