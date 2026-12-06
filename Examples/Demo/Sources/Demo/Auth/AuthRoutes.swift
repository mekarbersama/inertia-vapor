import Fluent
import Foundation
import Inertia
import Vapor

struct AuthRoutes: RouteCollection {
    let live: LiveHub
    private let throttle = LoginThrottle()

    func boot(routes: any RoutesBuilder) throws {
        routes.get("login", use: loginPage)
        routes.post("login", use: login)
        routes.post("logout", use: logout)
    }

    private struct Credentials: Content {
        let email: String?
        let password: String?
        let remember: String?
    }

    private func loginPage(_ request: Request) async throws -> Response {
        if request.auth.has(DemoUser.self) {
            return request.redirect(to: "/dashboard")
        }
        if request.session.data[DemoSession.csrf] == nil {
            request.session.data[DemoSession.csrf] = DemoSession.newToken()
        }
        return try await request.inertia.render("Auth/Login", props: ["status": .value(Optional<String>.none)]).encodeResponse(for: request)
    }

    private func login(_ request: Request) async throws -> Response {
        if request.auth.has(DemoUser.self) {
            return request.redirect(to: "/dashboard")
        }

        let credentials = try request.content.decode(Credentials.self)
        let email = credentials.email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        var required: [String: String] = [:]
        if email.isEmpty { required["email"] = "The email field is required." }
        if credentials.password?.isEmpty != false { required["password"] = "The password field is required." }
        if let response = try await request.validateForm(required, fallback: "/login") { return response }

        let key = email.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            + "|" + (request.remoteAddress?.ipAddress ?? "")
        if let retry = await throttle.record(key) {
            return Response(
                status: .tooManyRequests,
                headers: ["Retry-After": String(retry), "Content-Type": "text/plain; charset=utf-8"],
                body: "Too Many Attempts."
            )
        }

        guard let password = credentials.password, password.utf8.count <= 72, !password.utf8.contains(0),
              let user = try await DemoUser.query(on: request.db).filter(\.$email == email).first(),
              try await request.password.async.verify(password, created: user.passwordHash).get()
        else {
            try request.inertia.withErrors(["email": "These credentials do not match our records."])
            return request.inertia.redirectBack(fallback: "/login")
        }

        let session = request.session
        let intended = session.data["auth.intended"] ?? "/dashboard"
        try await rotateSession(on: request)
        session.data = [
            DemoSession.userID: try String(user.requireID()),
            DemoSession.lastActivity: String(Date.now.timeIntervalSince1970),
            DemoSession.csrf: DemoSession.newToken(),
        ]
        if ["1", "on", "true"].contains(credentials.remember ?? "") {
            session.data[DemoSession.remember] = "1"
        }
        await throttle.clear(key)
        return request.redirect(to: intended)
    }

    private func logout(_ request: Request) async throws -> Response {
        if let session = request.session.id { await live.disconnect(session: session) }
        request.auth.logout(DemoUser.self)
        try await rotateSession(on: request)
        request.session.data = [DemoSession.csrf: DemoSession.newToken()]
        request.inertia.clearHistory()
        return request.redirect(to: "/login")
    }

    private func rotateSession(on request: Request) async throws {
        if let id = request.session.id {
            try await request.application.sessions.driver.deleteSession(id, for: request).get()
            request.session.id = nil
        }
    }
}
