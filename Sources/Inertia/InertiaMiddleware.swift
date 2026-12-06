import Vapor

public struct InertiaMiddleware: AsyncMiddleware {
    /// Return a page for a 403, 404, 500, or 503, or nil to use Vapor's response.
    public typealias ErrorHandler = @Sendable (Request, HTTPResponseStatus) async throws -> InertiaResponse?

    private let onError: ErrorHandler?

    public init(onError: ErrorHandler? = nil) {
        self.onError = onError
    }

    public func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        try await PageDelivery.track(on: request) {
            try await handle(request, chainingTo: next)
        }
    }

    private func handle(_ request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        if request.inertia.isInertiaVisit, request.method == .GET,
           let version = try await request.inertia.assetVersion(),
           request.headers.first(name: "X-Inertia-Version") != version {
            let reload = request.inertia.location(request.inertia.pageURL)
            reload.headers.add(name: "X-Inertia-Version", value: version)
            return reload
        }

        let response: Response
        do {
            response = try await next.respond(to: request)
        } catch let result as PrecognitionResult {
            return try result.response()
        } catch let error as ValidationsError where request.inertia.isInertiaVisit && request.application.inertia.captureValidationsError {
            try request.inertia.withErrors(error.fieldMessages())
            return request.inertia.redirectBack()
        } catch {
            let status = (error as? any AbortError)?.status ?? .internalServerError
            guard let page = try await errorPage(for: status, on: request) else { throw error }
            request.logger.report(error: error)
            return page
        }
        if let page = try await errorPage(for: response.status, on: request) {
            return page
        }
        let vary = response.headers[canonicalForm: .vary]
        if !vary.contains(where: { $0 == "*" || $0.lowercased() == "x-inertia" }) {
            response.headers.add(name: .vary, value: "X-Inertia")
        }
        guard request.inertia.isInertiaVisit else { return response }

        if [.ok, .noContent].contains(response.status), response.body.count == 0,
           request.headers.first(name: "Precognition") != "true" {
            response.status = .seeOther
            response.headers.replaceOrAdd(name: .location, value: request.inertia.backURL())
        }
        if [.movedPermanently, .found].contains(response.status),
           [.PUT, .PATCH, .DELETE].contains(request.method) {
            response.status = .seeOther
        }
        if [301, 302, 303, 307, 308].contains(response.status.code),
           let location = response.headers.first(name: .location), location.contains("#"),
           request.headers.first(name: "Purpose")?.lowercased() != "prefetch" {
            response.status = .conflict
            response.headers.remove(name: .location)
            response.headers.replaceOrAdd(name: "X-Inertia-Redirect", value: location)
            response.body = .empty
        }
        return response
    }

    private func errorPage(for status: HTTPResponseStatus, on request: Request) async throws -> Response? {
        guard [.forbidden, .notFound, .internalServerError, .serviceUnavailable].contains(status),
              let handler = onError ?? request.application.inertia.onError,
              let page = try await handler(request, status) else { return nil }
        return try await page.status(status).encodeResponse(for: request)
    }
}
