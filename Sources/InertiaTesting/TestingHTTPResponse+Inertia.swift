import Foundation
import Testing
import VaporTesting

extension AssertableInertia {
    /// Read the Page Object from an Inertia JSON response or an initial HTML visit.
    public init(_ response: TestingHTTPResponse) throws {
        switch response.headers.contentType {
        case .json:
            guard response.headers.first(name: "X-Inertia") == "true" else {
                throw PageInspectionError("Expected X-Inertia: true on a JSON response.")
            }
            try self.init(data: Data(response.body.readableBytesView))
        case .html:
            try self.init(data: pageScript(in: response.body.string))
        default: throw PageInspectionError("Expected an Inertia JSON or HTML response (HTTP \(response.status.code)).")
        }
    }
}

/// Assert on either kind of Inertia visit. A decoding failure is recorded at the call site.
public func assertInertia(
    _ response: TestingHTTPResponse,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ inspect: (AssertableInertia) throws -> Void
) rethrows {
    let page: AssertableInertia
    do {
        page = try AssertableInertia(response)
    } catch {
        Issue.record("Cannot inspect Inertia response: \(error)", sourceLocation: sourceLocation)
        return
    }
    try inspect(page)
}

extension TestingHTTPResponse {
    public func assertInertia(
        sourceLocation: SourceLocation = #_sourceLocation,
        _ inspect: (AssertableInertia) throws -> Void
    ) rethrows {
        try InertiaTesting.assertInertia(self, sourceLocation: sourceLocation, inspect)
    }
}
