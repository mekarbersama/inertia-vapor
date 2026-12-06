import Inertia
import Leaf
import LeafKit
import Vapor

/// Renders a named Leaf Root View with the `#inertiaHead()` and `#inertia()` tags.
///
/// Set `app.inertia.rootViewRenderer = LeafRootViewRenderer(template: "app")`
/// to render `app.leaf`. Each key supplied to `withViewData` is a template variable.
public struct LeafRootViewRenderer: RootViewRenderer {
    private let template: String

    public init(template: String) {
        self.template = template
    }

    public func render(_ context: InertiaRootViewContext, on request: Request) async throws -> String {
        let leaf = request.leaf
        var tags = leaf.tags
        tags["inertiaHead"] = MarkupTag(html: context.ssrHead)
        tags["inertia"] = MarkupTag(html: context.pageScriptTag + context.appMountElement)
        let renderer = LeafRenderer(
            configuration: leaf.configuration,
            tags: tags,
            cache: leaf.cache,
            sources: leaf.sources,
            eventLoop: leaf.eventLoop,
            userInfo: leaf.userInfo
        )
        let data = ViewData(values: context.viewData)
        let bytes = try await renderer.render(path: template, context: data).get()
        return String(buffer: bytes)
    }
}

/// Only markup supplied by the core Root View contract bypasses Leaf's HTML escaping.
private struct MarkupTag: UnsafeUnescapedLeafTag {
    let html: String

    func render(_ context: LeafContext) throws -> LeafData {
        try context.requireParameterCount(0)
        return .string(html)
    }
}

private struct ViewData: Encodable {
    let values: [String: any Encodable & Sendable]

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: BasicCodingKey.self)
        for (name, value) in values {
            try container.encode(value, forKey: .key(name))
        }
    }
}
