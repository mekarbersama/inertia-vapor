import Foundation
import Inertia

struct PageInspectionError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// A decoded Page Object. Reading or decoding its values requires no test runner.
public struct AssertableInertia: Sendable {
    public let component: String
    public let url: String
    public let version: String?
    let root: JSONValue
    var propScope = "props"

    public init(data: Data) throws {
        do {
            root = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw PageInspectionError("Invalid Page Object JSON: \(error)")
        }
        guard case .object(let page) = root else { throw PageInspectionError("Expected a Page Object.") }
        guard case .string(let component) = page["component"] else {
            throw PageInspectionError("Expected a string at component.")
        }
        guard case .string(let url) = page["url"] else {
            throw PageInspectionError("Expected a string at url.")
        }
        guard case .object = page["props"] else { throw PageInspectionError("Expected an object at props.") }
        switch page["version"] {
        case .string(let value): self.version = value
        case .null: self.version = nil
        default: throw PageInspectionError("Expected a string or null at version.")
        }
        self.component = component
        self.url = url
    }

    /// Decode a value at a dot path relative to the Page Object, such as "props.users.0.name".
    public func decode<T: Decodable>(_ type: T.Type, at path: String) throws -> T {
        try decode(type, at: path.components(separatedBy: "."))
    }

    /// Use individual path components when a key contains a literal period.
    public func decode<T: Decodable>(_ type: T.Type, at path: [String]) throws -> T {
        guard let value = value(at: path) else { throw PageInspectionError("Missing Page Object path \(path).") }
        return try JSONDecoder().decode(type, from: JSONEncoder().encode(value))
    }

    func value(at path: String) -> JSONValue? {
        value(at: path.components(separatedBy: "."))
    }

    func value(at path: [String]) -> JSONValue? {
        var value = root
        for key in path {
            switch value {
            case .object(let fields):
                guard let child = fields[key] else { return nil }
                value = child
            case .array(let items):
                guard let index = Int(key), items.indices.contains(index) else { return nil }
                value = items[index]
            default: return nil
            }
        }
        return value
    }
}
