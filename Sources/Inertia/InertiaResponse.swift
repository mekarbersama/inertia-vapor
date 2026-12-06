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

    func resolve(on request: Request, encoder: JSONEncoder) async throws -> [String: JSONValue] {
        switch self {
        case .encodable(let props):
            return try JSONDecoder().decode([String: JSONValue].self, from: encoder.encode(props))
        case .dictionary(let props):
            var values = [String: JSONValue]()
            for (key, prop) in props {
                let value = try await prop.resolve(on: request)
                values[key] = try JSONDecoder().decode(JSONValue.self, from: encoder.encode(value))
            }
            return values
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

    private enum CodingKeys: String, CodingKey { case component, props, url, version, encryptHistory, clearHistory }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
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
    var responseStatus: HTTPResponseStatus = .ok
    var viewData: [String: any Encodable & Sendable] = [:]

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
        let values = try await props.resolve(on: request, encoder: configuration.jsonEncoder)
        let page = InertiaPage(
            component: component, props: values, url: url, version: try await request.inertia.assetVersion(),
            encryptHistory: historyEncryption ?? request.storage[EncryptHistoryKey.self] ?? configuration.encryptHistory,
            clearHistory: clearsHistory || request.storage[ClearHistoryKey.self] == true
        )
        let json = try JSONEncoder().encode(page)
        var headers: HTTPHeaders = ["Vary": "X-Inertia"]
        if request.inertia.isInertiaVisit {
            headers.contentType = .json
            headers.add(name: "X-Inertia", value: "true")
            return Response(status: responseStatus, headers: headers, body: .init(data: json))
        }

        let scriptJSON = String(decoding: json, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        let context = InertiaRootViewContext(
            pageScriptTag: #"<script data-page="app" type="application/json">\#(scriptJSON)</script>"#,
            appMountElement: #"<div id="app"></div>"#,
            ssrHead: "",
            page: page,
            viewData: viewData
        )
        let html = try await configuration.rootViewRenderer.render(context, on: request)
        headers.contentType = .html
        return Response(status: responseStatus, headers: headers, body: .init(string: html))
    }
}
