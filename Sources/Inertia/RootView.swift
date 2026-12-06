import Vapor

public struct InertiaRootViewContext: Sendable {
    static let pageScriptOpeningTag = #"<script data-page="app" type="application/json">"#

    public let pageScriptTag: String
    public let appMountElement: String
    public let ssrHead: String
    public let page: InertiaPage
    public let viewData: [String: any Encodable & Sendable]
}

public protocol RootViewRenderer: Sendable {
    func render(_ context: InertiaRootViewContext, on request: Request) async throws -> String
}

public struct HTMLRootViewRenderer: RootViewRenderer {
    private let renderHTML: @Sendable (InertiaRootViewContext, Request) async throws -> String

    public init(_ render: @escaping @Sendable (InertiaRootViewContext, Request) async throws -> String) {
        self.renderHTML = render
    }

    public init() {
        self.init { context, _ in
            """
            <!doctype html>
            <html><head><meta charset="utf-8">\(context.ssrHead)</head>
            <body>\(context.pageScriptTag)\(context.appMountElement)</body></html>
            """
        }
    }

    public func render(_ context: InertiaRootViewContext, on request: Request) async throws -> String {
        try await renderHTML(context, request)
    }
}
