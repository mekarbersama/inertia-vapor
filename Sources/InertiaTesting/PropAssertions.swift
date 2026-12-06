import Foundation
import Inertia
import Testing

extension AssertableInertia {
    @discardableResult
    public func component(_ expected: String, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("component", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func url(_ expected: String, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("url", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func version(_ expected: String?, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("version", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func `where`(_ path: String, _ expected: some Encodable, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check(propScope + "." + path, equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func missing(_ path: String, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        let key = propScope + "." + path
        if value(at: key) != nil {
            Issue.record("Expected \(key) to be missing.", sourceLocation: sourceLocation)
        }
        return self
    }

    @discardableResult
    public func has(_ path: String, count: Int? = nil, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        let key = propScope + "." + path
        guard let value = value(at: key) else {
            Issue.record("Missing \(key).", sourceLocation: sourceLocation)
            return self
        }
        if let count {
            let actual: Int
            switch value {
            case .array(let items): actual = items.count
            case .object(let fields): actual = fields.count
            default:
                Issue.record("Expected a collection at \(key).", sourceLocation: sourceLocation)
                return self
            }
            if actual != count {
                Issue.record("Expected \(count) entries at \(key), found \(actual).", sourceLocation: sourceLocation)
            }
        }
        return self
    }

    /// Run prop assertions relative to an object or array and then resume the outer scope.
    @discardableResult
    public func has(_ path: String, sourceLocation: SourceLocation = #_sourceLocation, _ inspect: (Self) throws -> Void) rethrows -> Self {
        var child = self
        child.propScope += "." + path
        switch value(at: child.propScope) {
        case .object, .array: try inspect(child)
        default: Issue.record("Expected a collection at \(child.propScope).", sourceLocation: sourceLocation)
        }
        return self
    }

    func check(
        _ path: String, key: String? = nil, equals expected: some Encodable,
        defaultValue: JSONValue? = nil, sourceLocation: SourceLocation
    ) -> Self {
        var components = path.components(separatedBy: ".")
        if let key { components.append(key) }
        let displayPath = components.joined(separator: ".")
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(expected)
            let expectedValue = try JSONDecoder().decode(JSONValue.self, from: data)
            let actual = value(at: components) ?? defaultValue
            if actual != expectedValue {
                let found = try actual.map { String(decoding: try encoder.encode($0), as: UTF8.self) } ?? "<missing>"
                Issue.record("Expected \(displayPath) to equal \(String(decoding: data, as: UTF8.self)), found \(found).", sourceLocation: sourceLocation)
            }
        } catch {
            Issue.record("Could not compare \(displayPath): \(error)", sourceLocation: sourceLocation)
        }
        return self
    }
}
