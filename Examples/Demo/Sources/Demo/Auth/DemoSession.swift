import Foundation
import Inertia
import Vapor

enum DemoSession {
    static let userID = "auth.userID"
    static let remember = "auth.remember"
    static let lastActivity = "auth.lastActivity"
    static let csrf = "auth.csrf"

    static func lifetime(of data: SessionData) -> TimeInterval {
        data[remember] == "1" ? 400 * 86_400 : 2 * 3600
    }

    static func expiration(of data: SessionData) -> Date? {
        guard let timestamp = data[lastActivity].flatMap(Double.init), timestamp.isFinite else { return nil }
        return Date(timeIntervalSince1970: timestamp + lifetime(of: data))
    }

    static func newToken() -> String {
        Data([UInt8].random(count: 32)).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

struct DemoSessionCookies: AsyncMiddleware {
    let secure: Bool

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let response = try await next.respond(to: request)
        response.headers.replaceOrAdd(name: .cacheControl, value: "private, no-store")
        if DemoSessionDriver.wasReplaced(on: request) {
            response.cookies[request.application.sessions.configuration.cookieName] = nil
            return response
        }
        guard request.hasSession, let token = request.session.data[DemoSession.csrf] else {
            if request.cookies["XSRF-TOKEN"] != nil {
                response.cookies["XSRF-TOKEN"] = .expired
            }
            return response
        }

        let data = request.session.data
        let expiration = DemoSession.expiration(of: data) ?? Date(timeIntervalSinceNow: DemoSession.lifetime(of: data))
        let cookieName = request.application.sessions.configuration.cookieName
        if var session = response.cookies[cookieName] {
            session.expires = expiration
            response.cookies[cookieName] = session
        }
        response.cookies["XSRF-TOKEN"] = .init(string: token, expires: expiration, isSecure: secure)
        return response
    }
}

struct DemoSessionAuth: AsyncMiddleware {
    let live: LiveHub

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let now = Date.now
        if request.hasSession, request.session.data[DemoSession.userID] != nil,
           (DemoSession.expiration(of: request.session.data) ?? .distantPast) <= now {
            if let expiredID = request.session.id {
                try await request.application.sessions.driver.deleteSession(expiredID, for: request).get()
                await live.disconnect(session: expiredID)
            }
            request.session.id = nil
            request.session.data = .init()
        }

        if ![HTTPMethod.GET, .HEAD, .OPTIONS].contains(request.method) {
            guard request.hasSession, let token = request.session.data[DemoSession.csrf],
                  let submitted = request.headers.first(name: "X-XSRF-TOKEN") ?? request.headers.first(name: "X-CSRF-TOKEN"),
                  token.utf8.secureCompare(to: submitted.utf8)
            else {
                throw Abort(.init(statusCode: 419), reason: "Page Expired")
            }
        }

        if request.hasSession,
           let id = request.session.data[DemoSession.userID].flatMap(Int.init),
           let user = try await DemoUser.find(id, on: request.db) {
            request.auth.login(user)
            request.session.data[DemoSession.lastActivity] = String(now.timeIntervalSince1970)
        }

        request.inertia.share([
            "name": .value("Inertia Kitchen Sink"),
            "auth": .object(["user": .value(try request.auth.get(DemoUser.self)?.summary())]),
            "sidebarOpen": .value(request.cookies["sidebar_state"]?.string ?? "true" == "true"),
            "queryMethod": .value(true),
            "demoResetAt": LiveProps.resetProp(authenticated: request.auth.has(DemoUser.self)),
        ])
        return try await next.respond(to: request)
    }
}

struct DemoRequiresLogin: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard request.auth.has(DemoUser.self) else {
            let url = request.url
            if request.method == .GET,
               url.path.hasPrefix("/"), !url.path.hasPrefix("//"), !url.path.contains("\\") {
                request.session.data["auth.intended"] = url.path + (url.query.map { "?" + $0 } ?? "")
            }
            return request.redirect(to: "/login")
        }
        return try await next.respond(to: request)
    }
}
