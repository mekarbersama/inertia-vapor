import Foundation
import Vapor

enum DemoVisit {
    static func timestamp() -> String {
        String(Date.now.ISO8601Format().dropLast()).replacingOccurrences(of: "T", with: " ")
    }

    static func previousURL(on request: Request, fallback: String) -> String {
        guard let referer = request.headers.first(name: .referer),
              let source = URLComponents(string: referer),
              let host = request.headers.first(name: .host),
              let origin = URLComponents(string: "http://" + host),
              source.host?.lowercased() == origin.host?.lowercased(),
              source.port == origin.port
        else { return fallback }

        let path = source.percentEncodedPath
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\\") else { return fallback }
        return path + (source.percentEncodedQuery.map { "?" + $0 } ?? "")
    }
}
