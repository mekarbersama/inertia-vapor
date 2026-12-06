import Vapor

/// Configure the external Inertia SSR server by assigning this to `app.inertia.ssr`.
public struct InertiaSSRConfiguration: Sendable {
    public var endpoint: URI
    public var timeout: Duration
    public var throwOnError: Bool
    public var routeFilter: @Sendable (Request) -> Bool

    public init(
        endpoint: URI = "http://127.0.0.1:13714/render",
        timeout: Duration = .seconds(2),
        throwOnError: Bool = false,
        routeFilter: @escaping @Sendable (Request) -> Bool = { _ in true }
    ) {
        self.endpoint = endpoint
        self.timeout = timeout
        self.throwOnError = throwOnError
        self.routeFilter = routeFilter
    }

    struct RenderedPage: Decodable {
        let head: [String]
        let body: String

        var mountElement: String {
            // The official renderer prefixes the mount with its copy of the hydration script.
            guard body.hasPrefix(InertiaRootViewContext.pageScriptOpeningTag),
                  let end = body.range(of: "</script>") else { return body }
            return String(body[end.upperBound...])
        }
    }

    func render(page: Data, on request: Request) async throws -> RenderedPage? {
        guard routeFilter(request) else { return nil }

        do {
            let response = try await request.client.post(endpoint, headers: ["Content-Type": "application/json"]) { outbound in
                outbound.body = ByteBuffer(bytes: page)
                outbound.timeout = .init(timeout)
            }
            guard (200..<300).contains(response.status.code) else {
                throw Abort(.badGateway, reason: "SSR server returned HTTP \(response.status.code)")
            }
            guard let rendered = try? response.content.decode(RenderedPage.self, using: JSONDecoder()) else {
                throw Abort(.badGateway, reason: "SSR server returned an invalid render response")
            }
            return rendered
        } catch {
            if throwOnError { throw error }
            request.logger.warning("Inertia SSR failed, falling back to client-side rendering", metadata: [
                "endpoint": .string(endpoint.string),
                "path": .string(request.url.path),
                "error": .string(String(describing: error)),
            ])
            return nil
        }
    }
}
