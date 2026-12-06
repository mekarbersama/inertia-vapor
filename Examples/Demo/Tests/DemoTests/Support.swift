@testable import Demo
import Foundation
import Testing
import VaporTesting

func withDemo(_ body: (Application) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let app = try await Application.make(.testing)
    do {
        try await Demo.configure(app, publicDirectory: directory.path + "/",
                                 databasePath: directory.appendingPathComponent("test.sqlite").path,
                                 developmentURL: "http://localhost:5173")
        try await body(app)
    } catch {
        try? await app.asyncShutdown()
        throw error
    }
    try await app.asyncShutdown()
}

func login(_ app: Application) async throws -> HTTPHeaders {
    func headers(from response: TestingHTTPResponse) throws -> HTTPHeaders {
        let cookies = response.headers[.setCookie].compactMap { $0.split(separator: ";").first }
        let token = try #require(cookies.first { $0.hasPrefix("XSRF-TOKEN=") })
        return ["Cookie": cookies.joined(separator: "; "), "X-XSRF-TOKEN": String(token.dropFirst("XSRF-TOKEN=".count)), "X-Inertia": "true"]
    }

    let client = try app.testing()
    let guest = try headers(from: try await client.sendRequest(.GET, "/login"))
    let signedIn = try await client.sendRequest(.POST, "/login", headers: guest) {
        try $0.content.encode(["email": "test@example.com", "password": "password"])
    }
    #expect(signedIn.headers.first(name: .location) == "/dashboard")
    return try headers(from: signedIn)
}
