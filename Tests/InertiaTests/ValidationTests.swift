import Foundation
import Inertia
import NIOConcurrencyHelpers
import Testing
import VaporTesting

@Suite struct ValidationTests {
    struct Account: Validatable {
        static func validations(_ rules: inout Validations) {
            rules.add("email", as: String.self, is: .email, customFailureDescription: "Enter a valid email")
        }
    }

    @Test func capturesVaporValidationOnlyOnInertiaVisitsWhenEnabled() async throws {
        try await withApp(configure: { app in
            app.middleware.use(app.sessions.middleware)
            app.middleware.use(InertiaMiddleware())
            app.post("account") { req in
                try Account.validate(content: req)
                return "Created"
            }
            app.get("form") { req in req.inertia.render("Form") }
        }) { app in
            var headers: HTTPHeaders = ["Content-Type": "application/json", "X-Inertia": "true",
                "Referer": "/form", "X-Inertia-Error-Bag": "profile"]
            let input = ByteBuffer(string: #"{"email":"invalid"}"#)
            let rejected = try await app.testing().sendRequest(.POST, "/account", headers: headers, body: input)
            #expect(rejected.status == .seeOther)
            #expect(rejected.headers.first(name: .location) == "/form")
            let cookie = try #require(rejected.headers.setCookie?["vapor-session"]?.string)
            let rendered = try await app.testing().sendRequest(.GET, "/form", headers: ["Cookie": "vapor-session=\(cookie)", "X-Inertia": "true"])
            let page = try #require(JSONSerialization.jsonObject(with: Data(rendered.body.readableBytesView)) as? [String: Any])
            #expect((page["props"] as? [String: Any])?["errors"] as? [String: [String: String]] == ["profile": ["email": "Enter a valid email"]])
            headers.remove(name: "X-Inertia")
            let traditional = try await app.testing().sendRequest(.POST, "/account", headers: headers, body: input)
            #expect(traditional.status == .badRequest)
            headers.add(name: "X-Inertia", value: "true")
            app.inertia.captureValidationsError = false
            let uncaptured = try await app.testing().sendRequest(.POST, "/account", headers: headers, body: input)
            #expect(uncaptured.status == .badRequest)
        }
    }

    struct Signup: Validatable {
        static let passwordChecks = NIOLockedValueBox(0)
        static func validations(_ rules: inout Validations) {
            rules.add("profile") { nested in
                nested.add("email", as: String.self, is: .email, customFailureDescription: "Invalid email")
                nested.add("password", as: String.self, is: .custom("password") { value in
                    passwordChecks.withLockedValue { $0 += 1 }
                    return value.count >= 8
                }, customFailureDescription: "Too short")
            }
        }
    }

    @Test func precognitionRunsOnlySelectedRulesAndStopsBeforeHandlerWrites() async throws {
        let writes = NIOLockedValueBox(0)
        try await withApp(configure: { app in
            app.middleware.use(InertiaMiddleware())
            app.post("signup") { req in
                try req.inertia.validate(Signup.self)
                writes.withLockedValue { $0 += 1 }
                return "Created"
            }
        }) { app in
            var headers: HTTPHeaders = ["Precognition": "true", "Precognition-Validate-Only": "profile.email",
                "Content-Type": "application/json"]
            let badEmail = ByteBuffer(string: #"{"profile":{"email":"invalid","password":"short"}}"#)
            let failure = try await app.testing().sendRequest(.POST, "/signup", headers: headers, body: badEmail)
            #expect(failure.status == .unprocessableEntity)
            #expect(failure.headers.first(name: "Precognition") == "true")
            let payload = try #require(JSONSerialization.jsonObject(with: Data(failure.body.readableBytesView)) as? [String: Any])
            #expect(payload["errors"] as? [String: String] == ["profile.email": "Invalid email"])
            let validEmail = ByteBuffer(string: #"{"profile":{"email":"test@example.org","password":"short"}}"#)
            let success = try await app.testing().sendRequest(.POST, "/signup", headers: headers, body: validEmail)
            #expect(success.status == .noContent)
            #expect(success.headers.first(name: "Precognition") == "true")
            #expect(success.headers.first(name: "Precognition-Success") == "true")
            #expect(Signup.passwordChecks.withLockedValue { $0 } == 0)
            #expect(writes.withLockedValue { $0 } == 0)
            headers.remove(name: "Precognition")
            let fullFailure = try await app.testing().sendRequest(.POST, "/signup", headers: headers, body: validEmail)
            #expect(fullFailure.status == .badRequest)
            #expect(Signup.passwordChecks.withLockedValue { $0 } == 1)
            #expect(writes.withLockedValue { $0 } == 0)
            let validSignup = ByteBuffer(string: #"{"profile":{"email":"test@example.org","password":"long enough"}}"#)
            let accepted = try await app.testing().sendRequest(.POST, "/signup", headers: headers, body: validSignup)
            #expect(accepted.status == .ok)
            #expect(writes.withLockedValue { $0 } == 1)
        }
    }

    @Test func customAsyncValidationReceivesSelectedFieldsAndStopsTheHandler() async throws {
        let checked = NIOLockedValueBox<[Set<String>?]>([])
        try await withApp(configure: { app in
            app.middleware.use(InertiaMiddleware())
            app.post("custom") { req async throws -> String in
                try await req.inertia.validate { fields in
                    checked.withLockedValue { $0.append(fields) }
                    guard fields?.contains("email") != false else { return [:] }
                    return ["email": "Unavailable"]
                }
                return "Created"
            }
        }) { app in
            var headers: HTTPHeaders = ["Precognition": "true", "Precognition-Validate-Only": "name"]
            let success = try await app.testing().sendRequest(.POST, "/custom", headers: headers)
            #expect(success.status == .noContent)
            headers.replaceOrAdd(name: "Precognition-Validate-Only", value: "email")
            let failure = try await app.testing().sendRequest(.POST, "/custom", headers: headers)
            #expect(failure.status == .unprocessableEntity)
            #expect(failure.body.string.contains("Unavailable"))
            headers.remove(name: "Precognition")
            let full = try await app.testing().sendRequest(.POST, "/custom", headers: headers)
            #expect(full.status == .badRequest)
            #expect(checked.withLockedValue { $0 } == [Set(["name"]), Set(["email"]), nil])
        }
    }

    @Test func unrequestedMissingChildCannotTriggerAnObjectLevelMessage() async throws {
        struct Profile: Validatable {
            static func validations(_ rules: inout Validations) {
                rules.add("profile", customFailureDescription: "Invalid profile") { fields in
                    fields.add("email", as: String.self, is: .email)
                    fields.add("name", as: String.self, is: .count(2...))
                }
            }
        }
        try await withApp(configure: { app in
            app.middleware.use(InertiaMiddleware())
            app.post("profile") { req in
                try req.inertia.validate(Profile.self)
                return "Updated"
            }
        }) { app in
            let response = try await app.testing().sendRequest(.POST, "/profile", headers: [
                "Content-Type": "application/json", "Precognition": "true", "Precognition-Validate-Only": "profile.email",
            ], body: ByteBuffer(string: #"{"profile":{"email":"test@example.org"}}"#))
            #expect(response.status == .noContent)
        }
    }
}
