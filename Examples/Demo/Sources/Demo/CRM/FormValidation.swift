import Inertia
import Vapor

extension Request {
    /// A Precognition check exits through InertiaMiddleware before the caller saves changes.
    func validateForm(_ errors: [String: String], fallback: String) async throws -> Response? {
        do {
            try await inertia.validate { _ in errors }
            return nil
        } catch is ValidationsError {
            try inertia.withErrors(errors)
            return inertia.redirectBack(fallback: fallback)
        }
    }
}
