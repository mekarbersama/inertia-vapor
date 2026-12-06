import Vapor

/// An opaque cursor or a numerical page identifier, preserved on the wire.
public enum ScrollPageToken: Encodable, Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral {
    case number(Int)
    case cursor(String)

    public init(integerLiteral value: Int) { self = .number(value) }
    public init(stringLiteral value: String) { self = .cursor(value) }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let page): try container.encode(page)
        case .cursor(let cursor): try container.encode(cursor)
        }
    }
}

public struct ScrollPageMetadata: Encodable, Sendable {
    public let pageName: String
    public let previousPage: ScrollPageToken?
    public let nextPage: ScrollPageToken?
    public let currentPage: ScrollPageToken?
    var reset = false

    public init(pageName: String, previousPage: ScrollPageToken?, nextPage: ScrollPageToken?, currentPage: ScrollPageToken?) {
        self.pageName = pageName
        self.previousPage = previousPage
        self.nextPage = nextPage
        self.currentPage = currentPage
    }

    private enum CodingKeys: CodingKey { case pageName, previousPage, nextPage, currentPage, reset }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pageName, forKey: .pageName)
        try container.encode(previousPage, forKey: .previousPage)
        try container.encode(nextPage, forKey: .nextPage)
        try container.encode(currentPage, forKey: .currentPage)
        try container.encode(reset, forKey: .reset)
    }
}

/// Encode the paginated prop and provide the tokens for its InfiniteScroll component.
public protocol Scrollable: Encodable, Sendable {
    var scrollMetadata: ScrollPageMetadata { get }
}

public struct ScrollProp: InertiaProp {
    let wrapper: String
    let load: @Sendable (Request) async throws -> any Scrollable

    public func resolve(on request: Request) async throws -> any Encodable & Sendable {
        try await load(request)
    }
}

extension InertiaProp where Self == ScrollProp {
    public static func scroll(_ source: some Scrollable, wrapper: String = "data") -> Self {
        .scroll(wrapper: wrapper) { _ in source }
    }

    public static func scroll(wrapper: String = "data", _ load: @escaping @Sendable (Request) async throws -> any Scrollable) -> Self {
        ScrollProp(wrapper: wrapper, load: load)
    }

    public static func scroll(wrapper: String = "data", _ load: @escaping @Sendable () async throws -> any Scrollable) -> Self {
        .scroll(wrapper: wrapper) { _ in try await load() }
    }
}
