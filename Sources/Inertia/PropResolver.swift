import Vapor

struct PropResolver {
    let request: Request
    let encoder: JSONEncoder
    let isPartial: Bool
    let only: Set<String>?
    let except: Set<String>

    init(request: Request, component: String?, encoder: JSONEncoder) {
        self.request = request
        self.encoder = encoder
        isPartial = component != nil && request.headers.first(name: "X-Inertia") == "true"
            && request.headers.first(name: "X-Inertia-Partial-Component") == component
        only = Self.names(in: request.headers, header: "X-Inertia-Partial-Data")
        except = Self.names(in: request.headers, header: "X-Inertia-Partial-Except") ?? []
    }

    static func names(in headers: HTTPHeaders, header: String) -> Set<String>? {
        let values = headers[header]
        guard !values.isEmpty else { return nil }
        return Set(values.flatMap { $0.split(separator: ",") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    func explicitlyRequests(_ path: String) -> Bool {
        isPartial && only?.contains { path == $0 || path.hasPrefix($0 + ".") || $0.hasPrefix(path + ".") } == true
    }

    func includes(_ path: String) -> Bool {
        guard isPartial else { return true }
        if except.contains(where: { path == $0 || path.hasPrefix($0 + ".") }) { return false }
        return only == nil || explicitlyRequests(path)
    }

    /// Unpack dictionary declarations such as "auth.user.name" before collecting shared keys.
    func unpack(_ props: InertiaProps, prefix: String = "") throws -> InertiaProps {
        var result = InertiaProps()
        // Install a parent before any more-specific declarations sharing its prefix.
        for (name, prop) in props.sorted(by: { $0.key < $1.key }) {
            let parts = name.components(separatedBy: ".")
            var child = prop
            if let object = prop as? ObjectProp {
                child = try ObjectProp(children: unpack(object.children, prefix: prefix + name + "."))
            }
            for part in parts.dropFirst().reversed() {
                child = ObjectProp(children: [part: child])
            }
            try overlay([parts[0]: child], onto: &result, prefix: prefix)
        }
        return result
    }

    /// Overlay declared objects before running closures so overridden children are never evaluated.
    func overlay(_ incoming: InertiaProps, onto props: inout InertiaProps, prefix: String = "") throws {
        for (key, prop) in incoming {
            let path = prefix + key
            if let previous = props[key] as? any ObjectPropSource,
               let next = prop as? any ObjectPropSource,
               includes(path) || (previous is ObjectProp && next is ObjectProp),
               let additions = try next.properties(encoder: encoder),
               var children = try previous.properties(encoder: encoder) {
                try overlay(additions, onto: &children, prefix: path + ".")
                props[key] = ObjectProp(children: children)
            } else {
                props[key] = prop
            }
        }
    }

    func resolve(_ props: InertiaProps, prefix: String = "") async throws -> [String: JSONValue] {
        var values = [String: JSONValue]()
        for (key, prop) in props {
            let path = prefix + key
            if let object = prop as? ObjectProp {
                // Even an unrequested container can hold a nested Always Prop.
                let children = try await resolve(object.children, prefix: path + ".")
                if !children.isEmpty || includes(path) { values[key] = .object(children) }
                continue
            }
            let always = prop is AlwaysProp
            if !always {
                guard includes(path) else { continue }
                if prop is OptionalProp && !explicitlyRequests(path) { continue }
            }
            let value = try await prop.resolve(on: request)
            let json = try JSONDecoder().decode(JSONValue.self, from: encoder.encode(value))
            values[key] = always || !isPartial ? json : filter(json, path: path)
        }
        return values
    }

    private func filter(_ value: JSONValue, path: String) -> JSONValue {
        guard case .object(let properties) = value else { return value }
        var included = [String: JSONValue]()
        for (key, child) in properties {
            let childPath = path + "." + key
            if includes(childPath) { included[key] = filter(child, path: childPath) }
        }
        return .object(included)
    }
}

private protocol ObjectPropSource {
    func properties(encoder: JSONEncoder) throws -> InertiaProps?
}

extension ObjectProp: ObjectPropSource {
    fileprivate func properties(encoder: JSONEncoder) throws -> InertiaProps? { children }
}

extension ValueProp: ObjectPropSource {
    fileprivate func properties(encoder: JSONEncoder) throws -> InertiaProps? {
        let json: JSONValue
        if let snapshot = value as? JSONValue {
            json = snapshot
        } else {
            json = try JSONDecoder().decode(JSONValue.self, from: encoder.encode(value))
        }
        guard case .object(let fields) = json else { return nil }
        return fields.mapValues { ValueProp<JSONValue>(value: $0) }
    }
}
