import NIOConcurrencyHelpers
import Vapor

/// Stores the adapter's JSON document for the current client. A nil write removes it.
public protocol InertiaFlashStore: Sendable {
    func read(on request: Request) throws -> String?
    func write(_ document: String?, on request: Request) throws

    /// Atomically transform this client's document. Distributed stores can perform this in a transaction.
    func update(on request: Request, _ change: (String?) throws -> String?) throws
}

private enum FlashUpdateLock: LockKey {}

extension InertiaFlashStore {
    public func update(on request: Request, _ change: (String?) throws -> String?) throws {
        try request.application.locks.lock(for: FlashUpdateLock.self).withLock {
            let original = try read(on: request)
            let updated = try change(original)
            if original != updated { try write(updated, on: request) }
        }
    }
}

/// Persists one-time page data in Vapor sessions. Install `app.sessions.middleware`
/// before `InertiaMiddleware()` to allow a first write from a browser without a cookie.
/// With route-group-only sessions, access `req.session` inside that group before its
/// first flash write. Vapor exposes an existing session through `req.hasSession`,
/// but does not expose whether a route group's session middleware has run.
/// Reads on stateless routes are empty. Writes without a confirmed session log a warning.
/// Concurrent requests sharing this application coordinate their delivery claims.
/// For multiple server processes, install a shared store with a transactional `update`.
public struct InertiaSessionFlashStore: InertiaFlashStore {
    private let sessionKey = "inertia.transient.v1"

    private let sessions = ActiveFlashSessions()

    public init() {}

    func begin(on request: Request) {
        guard request.hasSession, let id = request.session.id,
              request.storage[FlashSessionLease.self]?.id != id else { return }
        request.storage[FlashSessionLease.self] = sessions.join(id, document: request.session.data[sessionKey])
    }

    fileprivate func reserve(_ state: TransientState, on request: Request) {
        guard let lease = request.storage[FlashSessionLease.self] else { return }
        sessions.reserve(state, for: lease)
    }

    fileprivate func release(on request: Request) {
        guard let lease = request.storage[FlashSessionLease.self] else { return }
        sessions.release(lease)
    }

    func synchronize(on request: Request) throws {
        guard let lease = request.storage[FlashSessionLease.self], request.hasSession,
              lease.id == request.session.id else { return }
        request.session.data[sessionKey] = try sessions.persistedDocument(for: lease.id)
    }

    public func read(on request: Request) -> String? {
        guard request.hasSession else { return nil }
        begin(on: request)
        if let id = request.session.id { return sessions.document(for: id) }
        return request.session.data[sessionKey]
    }

    public func write(_ document: String?, on request: Request) {
        // Vapor creates the session lazily on the first request without a cookie.
        // Only initialize one for an explicit write when the global middleware is installed.
        guard request.hasSession || (document != nil && canInitializeSession(on: request)) else {
            if document != nil { request.logger.warning("Inertia flash requires an active Vapor session") }
            return
        }
        begin(on: request)
        if let id = request.session.id { sessions.write(document, for: id) }
        request.session.data[sessionKey] = document
    }

    private func canInitializeSession(on request: Request) -> Bool {
        guard request.storage[PageDelivery.self] != nil else { return false }
        return request.application.middleware.resolve()
            .prefix { !($0 is InertiaMiddleware) }
            .contains { $0 is SessionsMiddleware }
    }
}

/// Vapor loads a separate SessionData snapshot for each request. Share only the
/// transient document while a session has live requests, then let the driver retain it.
private final class ActiveFlashSessions: Sendable {
    private struct Entry {
        var document: String?
        var requests = 0
        var reservations: [(ObjectIdentifier, TransientState)] = []
    }
    private let entries = NIOLockedValueBox<[SessionID: Entry]>([:])

    func join(_ id: SessionID, document: String?) -> FlashSessionLease {
        entries.withLockedValue { $0[id, default: Entry(document: document)].requests += 1 }
        return FlashSessionLease(id: id, sessions: self)
    }

    func document(for id: SessionID) -> String? {
        entries.withLockedValue { $0[id]?.document }
    }

    func write(_ document: String?, for id: SessionID) {
        entries.withLockedValue { $0[id]?.document = document }
    }

    func reserve(_ state: TransientState, for lease: FlashSessionLease) {
        entries.withLockedValue { entries in
            entries[lease.id]?.reservations.append((ObjectIdentifier(lease), state))
        }
    }

    func release(_ lease: FlashSessionLease) {
        entries.withLockedValue { entries in
            entries[lease.id]?.reservations.removeAll { $0.0 == ObjectIdentifier(lease) }
        }
    }

    func persistedDocument(for id: SessionID) throws -> String? {
        guard let entry = entries.withLockedValue({ $0[id] }) else { return nil }
        guard !entry.reservations.isEmpty else { return entry.document }
        // A sibling request can finish and save its session while this renderer
        // is suspended. Keep reserved values durable until that renderer succeeds.
        var state = TransientState()
        for (_, reserved) in entry.reservations { state.merge(reserved) }
        if let newer = try TransientState.decode(entry.document) { state.merge(newer) }
        return try state.encoded()
    }

    func leave(_ id: SessionID) {
        entries.withLockedValue { entries in
            entries[id]?.requests -= 1
            if entries[id]?.requests == 0 { entries[id] = nil }
        }
    }
}

private final class FlashSessionLease: StorageKey, Sendable {
    typealias Value = FlashSessionLease
    let id: SessionID
    let sessions: ActiveFlashSessions

    init(id: SessionID, sessions: ActiveFlashSessions) {
        self.id = id
        self.sessions = sessions
    }

    deinit { sessions.leave(id) }
}

struct TransientState: Codable {
    var flash: [String: JSONValue] = [:]
    var errors: [String: JSONValue] = [:]
    var preserveFragment = false

    var clearHistory: Bool? // Optional for documents created before history directives were persisted.

    init() {}

    func encoded() throws -> String {
        try String(decoding: JSONEncoder().encode(self), as: UTF8.self)
    }

    mutating func merge(_ newer: Self) {
        flash.merge(newer.flash) { _, new in new }
        errors.merge(newer.errors) { _, new in new }
        preserveFragment = preserveFragment || newer.preserveFragment
        if newer.clearHistory == true { clearHistory = true }
    }

    static func decode(_ document: String?) throws -> Self? {
        guard let document else { return nil }
        return try JSONDecoder().decode(Self.self, from: Data(document.utf8))
    }
}

extension InertiaRequest {
    private func updateTransientState(_ update: (inout TransientState) throws -> Void) throws {
        let store = request.application.inertia.flashStore
        try store.update(on: request) { original in
            var state = try TransientState.decode(original) ?? .init()
            try update(&state)
            return try state.encoded()
        }
    }

    public func flash(_ key: String, _ value: some Encodable & Sendable) throws {
        let json = try JSONDecoder().decode(JSONValue.self, from: request.application.inertia.jsonEncoder.encode(value))
        try updateTransientState { $0.flash[key] = json }
    }

    public func withErrors(_ errors: [String: String], bag: String? = nil) throws {
        try updateTransientState { state in
            let messages = errors.mapValues(JSONValue.string)
            if let bag = bag ?? request.headers.first(name: "X-Inertia-Error-Bag"), !bag.isEmpty {
                state.errors[bag] = .object(messages)
            } else {
                state.errors.merge(messages) { _, new in new }
            }
        }
    }

    public func preserveFragment() throws {
        try updateTransientState { $0.preserveFragment = true }
    }
}

/// A request borrows a document while rendering. Delivery of the final page
/// commits the claim. Redirects, replaced pages, and render failures return it.
struct PageDelivery: StorageKey, Sendable {
    typealias Value = PageDelivery

    var pending: TransientState?
    var candidate: Response?

    static func track(on request: Request, _ operation: () async throws -> Response) async throws -> Response {
        guard request.storage[Self.self] == nil else { return try await operation() }
        let store = request.application.inertia.flashStore as? InertiaSessionFlashStore
        store?.begin(on: request)
        request.storage[Self.self] = .init()
        defer { request.storage[Self.self] = nil }
        let response: Response
        do {
            response = try await operation()
        } catch {
            try finish(nil, on: request)
            try store?.synchronize(on: request)
            throw error
        }
        try finish(response, on: request)
        try store?.synchronize(on: request)
        return response
    }

    static func claim(on request: Request, adding directives: TransientState) throws -> TransientState {
        var delivery = request.storage[Self.self] ?? .init()
        let store = request.application.inertia.flashStore
        try store.update(on: request) { document in
            if let next = try TransientState.decode(document) {
                (store as? InertiaSessionFlashStore)?.reserve(next, on: request)
                delivery.add(next)
            }
            return nil
        }
        delivery.add(directives)
        delivery.candidate = nil
        request.storage[Self.self] = delivery
        return delivery.pending ?? .init()
    }

    mutating func add(_ state: TransientState) {
        guard !state.flash.isEmpty || !state.errors.isEmpty || state.preserveFragment || state.clearHistory == true else { return }
        if pending == nil { pending = state } else { pending?.merge(state) }
    }

    static func finish(_ response: Response?, on request: Request) throws {
        guard let delivery = request.storage[Self.self] else { return }
        defer { (request.application.inertia.flashStore as? InertiaSessionFlashStore)?.release(on: request) }
        if let response, delivery.candidate === response,
           !(300..<400).contains(response.status.code), response.status != .noContent,
           response.body.count != 0, request.method != .HEAD { return }

        var undelivered = delivery.pending
        if request.storage[ClearHistoryKey.self] == true {
            if undelivered == nil { undelivered = .init() }
            undelivered?.clearHistory = true
        }
        guard var pending = undelivered else { return }
        try request.application.inertia.flashStore.update(on: request) { document in
            if let newer = try TransientState.decode(document) { pending.merge(newer) }
            return try pending.encoded()
        }
    }
}
