import Vapor

public struct InertiaRequest: Sendable {
    let request: Request

    public func render(_ component: String, props: [String: any InertiaProp] = [:]) -> InertiaResponse {
        InertiaResponse(component: component, props: .dictionary(props))
    }

    public func render(_ component: String, props: some Encodable & Sendable) -> InertiaResponse {
        InertiaResponse(component: component, props: .encodable(props))
    }
}

extension Request {
    public var inertia: InertiaRequest { InertiaRequest(request: self) }
}

enum PageProps: Sendable {
    case dictionary([String: any InertiaProp])
    case encodable(any Encodable & Sendable)

    func declarations(using resolver: PropResolver) throws -> InertiaProps {
        switch self {
        case .encodable(let props):
            let values = try JSONDecoder().decode([String: JSONValue].self, from: resolver.encoder.encode(props))
            return values.mapValues { ValueProp(value: $0) }
        case .dictionary(let props):
            return try resolver.unpack(props)
        }
    }
}

public struct InertiaPage: Encodable, Sendable {
    public let component: String
    public let props: any Encodable & Sendable
    public let url: String
    public let version: String?
    public let encryptHistory: Bool
    public let clearHistory: Bool

    let flash: [String: JSONValue]?
    public let preserveFragment: Bool
    var propMetadata = PropMetadata()

    public let sharedProps: [String]?

    private enum CodingKeys: String, CodingKey {
        case component, props, url, version, sharedProps, encryptHistory, clearHistory, flash, preserveFragment
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(flash, forKey: .flash)
        if preserveFragment { try container.encode(true, forKey: .preserveFragment) }
        try propMetadata.encode(to: encoder)
        try container.encodeIfPresent(sharedProps, forKey: .sharedProps)
        try container.encode(component, forKey: .component)
        try container.encode(props, forKey: .props)
        try container.encode(url, forKey: .url)
        try container.encode(version, forKey: .version)
        if encryptHistory { try container.encode(true, forKey: .encryptHistory) }
        if clearHistory { try container.encode(true, forKey: .clearHistory) }
    }
}

public struct InertiaResponse: AsyncResponseEncodable, Sendable {
    let component: String
    let props: PageProps
    var historyEncryption: Bool?
    var clearsHistory = false
    var preservesFragment = false
    var flashValues: [String: any Encodable & Sendable] = [:]
    var responseStatus: HTTPResponseStatus = .ok
    var viewData: [String: any Encodable & Sendable] = [:]

    public func flash(_ key: String, _ value: some Encodable & Sendable) -> Self {
        var response = self
        response.flashValues[key] = value
        return response
    }

    public func preserveFragment() -> Self {
        var response = self
        response.preservesFragment = true
        return response
    }

    public func status(_ status: HTTPResponseStatus) -> Self {
        var response = self
        response.responseStatus = status
        return response
    }

    public func withViewData(_ data: [String: any Encodable & Sendable]) -> Self {
        var response = self
        response.viewData.merge(data) { _, new in new }
        return response
    }

    public func encodeResponse(for request: Request) async throws -> Response {
        let url = request.inertia.pageURL
        let configuration = request.application.inertia
        let resolver = PropResolver(request: request, component: component, encoder: configuration.jsonEncoder)
        var shared = InertiaProps()
        for layer in try await request.inertia.sharedPropLayers(configuration: configuration) {
            try resolver.overlay(resolver.unpack(layer), onto: &shared)
        }
        let sharedKeys = configuration.exposeSharedPropKeys && !shared.isEmpty ? shared.keys.sorted() : nil
        var declarations = shared
        try resolver.overlay(props.declarations(using: resolver), onto: &declarations)
        // Validation errors are reserved and always included, even on a Partial Reload.
        declarations.removeValue(forKey: "errors")
        var metadata = PropMetadata()
        var values = try await resolver.resolve(declarations, metadata: &metadata)
        let transient = try TransientState.load(from: configuration.flashStore, on: request)
        var flash = transient?.flash ?? [:]
        for (key, value) in flashValues {
            flash[key] = try JSONDecoder().decode(JSONValue.self, from: configuration.jsonEncoder.encode(value))
        }
        values["errors"] = .object(transient?.errors ?? [:])
        let page = InertiaPage(
            component: component, props: values, url: url, version: try await request.inertia.assetVersion(),
            encryptHistory: historyEncryption ?? request.storage[EncryptHistoryKey.self] ?? configuration.encryptHistory,
            clearHistory: clearsHistory || request.storage[ClearHistoryKey.self] == true,
            flash: flash.isEmpty ? nil : flash,
            preserveFragment: preservesFragment || transient?.preserveFragment == true,
            propMetadata: metadata, sharedProps: sharedKeys
        )
        let json = try JSONEncoder().encode(page)
        var headers: HTTPHeaders = ["Vary": "X-Inertia"]
        if request.inertia.isInertiaVisit {
            headers.contentType = .json
            headers.add(name: "X-Inertia", value: "true")
            let response = Response(status: responseStatus, headers: headers, body: .init(data: json))
            if transient != nil { try PageDelivery.rendered(response, store: configuration.flashStore, on: request) }
            return response
        }

        let renderedPage = try await configuration.ssr?.render(page: json, on: request)
        let scriptJSON = String(decoding: json, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        let context = InertiaRootViewContext(
            pageScriptTag: InertiaRootViewContext.pageScriptOpeningTag + scriptJSON + "</script>",
            appMountElement: renderedPage?.mountElement ?? #"<div id="app"></div>"#,
            ssrHead: renderedPage?.head.joined(separator: "\n") ?? "",
            page: page,
            viewData: viewData
        )
        let html = try await configuration.rootViewRenderer.render(context, on: request)
        headers.contentType = .html
        let response = Response(status: responseStatus, headers: headers, body: .init(string: html))
        if transient != nil { try PageDelivery.rendered(response, store: configuration.flashStore, on: request) }
        return response
    }
}
