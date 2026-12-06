import Foundation
import Vapor

extension InertiaRequest {
    var isInertiaVisit: Bool {
        request.headers.first(name: "X-Inertia") == "true"
    }

    var pageURL: String {
        request.url.path + (request.url.query.map { "?" + $0 } ?? "")
    }

    /// Instruct the browser to perform a full navigation, including for external URLs.
    public func location(_ url: String) -> Response {
        if isInertiaVisit {
            return Response(status: .conflict, headers: ["X-Inertia-Location": url, "Vary": "X-Inertia"])
        }
        return Response(status: .found, headers: ["Location": url, "Vary": "X-Inertia"])
    }

    /// Returns a 303 to the referring page or a local fallback.
    public func redirectBack(fallback: String? = nil) -> Response {
        request.redirect(to: backURL(fallback: fallback))
    }

    func backURL(fallback: String? = nil) -> String {
        request.headers.first(name: .referer).flatMap(localURL)
            ?? fallback.flatMap(localURL)
            ?? localURL(request.application.inertia.redirectBackFallback)
            ?? "/"
    }

    private func localURL(_ value: String) -> String? {
        guard !value.contains("\\"), value.rangeOfCharacter(from: .controlCharacters) == nil,
              value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              value.removingPercentEncoding != nil else { return nil }
        if value.hasPrefix("/") { return value.hasPrefix("//") ? nil : value }

        guard let target = URLComponents(string: value),
              let scheme = target.scheme?.lowercased(), ["http", "https"].contains(scheme),
              request.url.scheme.map({ $0.lowercased() == scheme }) ?? true,
              target.user == nil, target.password == nil,
              let host = target.host, !host.isEmpty,
              let authority = request.headers.first(name: .host),
              let origin = URLComponents(string: "\(scheme)://\(authority)"),
              origin.host?.lowercased() == host.lowercased(),
              origin.user == nil, origin.password == nil, origin.path.isEmpty,
              origin.query == nil, origin.fragment == nil else { return nil }
        let defaultPort = scheme == "https" ? 443 : 80
        guard (origin.port ?? defaultPort) == (target.port ?? defaultPort) else { return nil }

        // Keep the browser's actual origin even when Vapor sits behind a TLS proxy.
        let path = target.percentEncodedPath.isEmpty ? "/" : target.percentEncodedPath
        guard !path.hasPrefix("//") else { return nil }
        return path + (target.percentEncodedQuery.map { "?" + $0 } ?? "")
            + (target.percentEncodedFragment.map { "#" + $0 } ?? "")
    }
}
