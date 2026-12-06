import Vapor

/// Stores the adapter's JSON document for the current client. A nil write removes it.
public protocol InertiaFlashStore: Sendable {
    func read(on request: Request) throws -> String?
    func write(_ document: String?, on request: Request) throws
}

/// Persists one-time page data in Vapor sessions. Install `app.sessions.middleware`
/// before `InertiaMiddleware()` to allow a first write from a browser without a cookie.
/// With route-group-only sessions, access `req.session` inside that group before its
/// first flash write. Vapor exposes an existing session through `req.hasSession`,
/// but does not expose whether a route group's session middleware has run.
/// Reads on stateless routes are empty. Writes without a confirmed session log a warning.
public struct InertiaSessionFlashStore: InertiaFlashStore {
    private let sessionKey = "inertia.transient.v1"

    public init() {}

    public func read(on request: Request) -> String? {
        guard request.hasSession else { return nil }
        return request.session.data[sessionKey]
    }

    public func write(_ document: String?, on request: Request) {
        // Vapor creates the session lazily on the first request without a cookie.
        // Only initialize one for an explicit write when the global middleware is installed.
        guard request.hasSession || (document != nil && canInitializeSession(on: request)) else {
            if document != nil { request.logger.warning("Inertia flash requires an active Vapor session") }
            return
        }
        request.session.data[sessionKey] = document
    }

    private func canInitializeSession(on request: Request) -> Bool {
        guard request.storage[PageDelivery.self] != nil else { return false }
        return request.application.middleware.resolve()
            .prefix { !($0 is InertiaMiddleware) }
            .contains { $0 is SessionsMiddleware }
    }
}

struct TransientState: Codable {
    var flash: [String: JSONValue] = [:]
    var errors: [String: JSONValue] = [:]
    var preserveFragment = false

    init() {}

    static func load(from store: any InertiaFlashStore, on request: Request) throws -> Self? {
        guard let document = try store.read(on: request) else { return nil }
        return try JSONDecoder().decode(Self.self, from: Data(document.utf8))
    }
}

extension InertiaRequest {
    private func updateTransientState(_ update: (inout TransientState) throws -> Void) throws {
        let store = request.application.inertia.flashStore
        var state = try TransientState.load(from: store, on: request) ?? .init()
        try update(&state)
        try store.write(String(decoding: JSONEncoder().encode(state), as: UTF8.self), on: request)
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

/// Routes can encode a page and still return a redirect, and error handling can
/// replace a page. A middleware-wrapped request consumes only the final page.
enum PageDelivery: StorageKey {
    typealias Value = PageDelivery
    case waiting
    case rendered(Response, any InertiaFlashStore)

    static func rendered(_ response: Response, store: any InertiaFlashStore, on request: Request) throws {
        guard !(300..<400).contains(response.status.code),
              response.status != .noContent, request.method != .HEAD else { return }
        if request.storage[Self.self] != nil {
            request.storage[Self.self] = .rendered(response, store)
        } else {
            try store.write(nil, on: request)
        }
    }

    static func finish(_ response: Response, on request: Request) throws -> Response {
        if case let .rendered(page, store) = request.storage[Self.self], page === response {
            try store.write(nil, on: request)
        }
        return response
    }
}
