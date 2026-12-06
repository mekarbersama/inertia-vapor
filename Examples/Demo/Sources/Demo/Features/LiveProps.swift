import Fluent
import Foundation
import Inertia
import Vapor

struct LiveProps: RouteCollection {
    let hub: LiveHub
    private let throttle = LoginThrottle(limit: 30)

    private struct Visitor {
        let session: SessionID
        let key: String
        var label: String { "Visitor " + key.prefix(6) }

        init(on request: Request) throws {
            guard let session = request.session.id else { throw Abort(.unauthorized) }
            self.session = session
            key = SHA256.hash(data: Data(session.string.utf8)).map { String(format: "%02X", $0) }.joined()
        }
    }

    private struct Vote: Content {
        let framework: String?
        let toOthers: Bool?
    }

    private struct Reaction: Content {
        let reaction: String?
    }

    private struct ValidationError: Content {
        let message: String
        let errors: [String: [String]]
    }

    func boot(routes: any RoutesBuilder) throws {
        let live = routes.grouped("features", "data-loading", "live-props")
        live.get(use: page)
        live.post("votes", use: castVote)
        live.post("reactions", use: addReaction)
        live.post("ticks", use: burstTicks)
    }

    static func resetProp(authenticated: Bool) -> any InertiaProp {
        guard authenticated else { return .value(Optional<String>.none) }
        return .lazy {
            try await DemoReset.marker(on: $0.db).timestamp
        }
    }

    private func page(_ request: Request) async throws -> InertiaResponse {
        let visitor = try Visitor(on: request)
        return request.inertia.render("Features/DataLoading/LiveProps", props: [
            "visitor": .value(visitor.label),
            "votes": .lazy { try await LiveData.votes(on: $0.db) },
            "yourVote": .lazy { try await LiveData.vote(of: visitor.key, on: $0.db) },
            "reactions": .lazy {
                try await LiveData.reactions(on: $0.db)
            },
            "ticks": .lazy { try await LiveData.ticks(on: $0.db) },
            "slowTicks": .lazy { try await LiveData.ticks(on: $0.db) },
        ])
    }

    private func castVote(_ request: Request) async throws -> Response {
        try await limit(on: request)
        let visitor = try Visitor(on: request)
        let submitted = try request.content.decode(Vote.self)
        guard let framework = submitted.framework, LiveData.frameworks.contains(framework) else {
            return try invalid("framework", "The selected framework is invalid.")
        }
        if try await LiveData.vote(framework, visitor: visitor.key, on: request.db) {
            let excluded = submitted.toOthers == true ? request.headers.first(name: "X-Socket-Id") : nil
            await hub.vote(visitor: visitor.label, framework: framework, excluding: excluded, session: visitor.session)
        }
        return Response(status: .noContent)
    }

    private func addReaction(_ request: Request) async throws -> Response {
        try await limit(on: request)
        let visitor = try Visitor(on: request)
        let submitted = try request.content.decode(Reaction.self)
        guard let reaction = submitted.reaction, LiveData.reactions.contains(reaction) else {
            return try invalid("reaction", "The selected reaction is invalid.")
        }
        let (counts, marker) = try await LiveData.addReaction(reaction, on: request.db)
        await hub.reaction(visitor: visitor.label, reaction: reaction, counts: counts, marker: marker)
        return Response(status: .noContent)
    }

    private func burstTicks(_ request: Request) async throws -> Response {
        try await limit(on: request)
        let marker = try await DemoReset.marker(on: request.db)
        await hub.burst(on: request.application.db, marker: marker, logger: request.logger)
        return Response(status: .noContent)
    }

    private func limit(on request: Request) async throws {
        if let retry = await throttle.record(request.remoteAddress?.ipAddress ?? "") {
            throw Abort(.tooManyRequests, headers: ["Retry-After": String(retry)])
        }
    }

    private func invalid(_ field: String, _ message: String) throws -> Response {
        let response = Response(status: .unprocessableEntity)
        try response.content.encode(ValidationError(message: message, errors: [field: [message]]))
        return response
    }
}
