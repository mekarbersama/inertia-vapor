import Vapor

public struct InertiaMiddleware: AsyncMiddleware {
    /// Return a page for a 403, 404, 500, or 503, or nil to use Vapor's response.
    public typealias ErrorHandler = @Sendable (Request, HTTPResponseStatus) async throws -> InertiaResponse?

    private let onError: ErrorHandler?

    public init(onError: ErrorHandler? = nil) {
        self.onError = onError
    }

    public func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        if request.inertia.isInertiaVisit, request.method == .GET,
           let version = try await request.inertia.assetVersion(),
           request.headers.first(name: "X-Inertia-Version") != version {
            let reload = request.inertia.location(request.inertia.pageURL)
            reload.headers.add(name: "X-Inertia-Version", value: version)
            return reload
        }

        request.storage[PageDelivery.self] = .waiting
        defer { request.storage[PageDelivery.self] = nil }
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
            return try PageDelivery.finish(page, on: request)
        }
        if let page = try await errorPage(for: response.status, on: request) {
            return try PageDelivery.finish(page, on: request)
        }
        let vary = response.headers[canonicalForm: .vary]
        if !vary.contains(where: { $0 == "*" || $0.lowercased() == "x-inertia" }) {
            response.headers.add(name: .vary, value: "X-Inertia")
        }
        guard request.inertia.isInertiaVisit else { return try PageDelivery.finish(response, on: request) }

        if [.ok, .noContent].contains(response.status), response.body.count == 0,
           request.headers.first(name: "Precognition") != "true" {
            response.status = .seeOther
            response.headers.replaceOrAdd(name: .location, value: request.inertia.backURL())
        }
        if [.movedPermanently, .found].contains(response.status),
           [.PUT, .PATCH, .DELETE].contains(request.method) {
            response.status = .seeOther
        }
        return try PageDelivery.finish(response, on: request)
    }

    private func errorPage(for status: HTTPResponseStatus, on request: Request) async throws -> Response? {
        guard [.forbidden, .notFound, .internalServerError, .serviceUnavailable].contains(status),
              let handler = onError ?? request.application.inertia.onError,
              let page = try await handler(request, status) else { return nil }
        return try await page.status(status).encodeResponse(for: request)
    }
}
