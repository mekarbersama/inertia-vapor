import Vapor

struct PropResolver {
    let request: Request
    let encoder: JSONEncoder
    let isPartial: Bool
    let resetProps: Set<String>
    let cachedOnceKeys: Set<String>
    let only: Set<String>?
    let except: Set<String>

    init(request: Request, component: String?, encoder: JSONEncoder) {
        self.request = request
        self.encoder = encoder
        isPartial = component != nil && request.inertia.isInertiaVisit
            && request.headers.first(name: "X-Inertia-Partial-Component") == component
        resetProps = Self.names(in: request.headers, header: "X-Inertia-Reset") ?? []
        cachedOnceKeys = request.inertia.isInertiaVisit
            ? Self.names(in: request.headers, header: "X-Inertia-Except-Once-Props") ?? [] : []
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

    private func includesWholeProp(_ path: String) -> Bool {
        guard isPartial else { return true }
        let selectsWholeProp = only?.contains { path == $0 || path.hasPrefix($0 + ".") } ?? true
        return selectsWholeProp && !except.contains { $0.hasPrefix(path + ".") }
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
               includes(path) || (previous as? ObjectProp)?.containsAlways == true,
               let additions = try next.properties(encoder: encoder),
               var children = try previous.properties(encoder: encoder) {
                try overlay(additions, onto: &children, prefix: path + ".")
                props[key] = ObjectProp(children: children)
            } else {
                props[key] = prop
            }
        }
    }

    func resolve(_ props: InertiaProps, metadata: inout PropMetadata, prefix: String = "") async throws -> [String: JSONValue] {
        var values = [String: JSONValue]()
        for (key, prop) in props {
            let path = prefix + key
            if let object = prop as? ObjectProp {
                // Even an unrequested container can hold a nested Always Prop.
                let children = try await resolve(object.children, metadata: &metadata, prefix: path + ".")
                if !children.isEmpty || includes(path) { values[key] = .object(children) }
                continue
            }
            let once = prop as? OnceProp
            let wrapped = once?.base ?? prop
            let merge = wrapped as? any MergeDeclaration
            let base = merge?.base ?? wrapped
            let always = base is AlwaysProp
            if !always {
                guard includes(path) else { continue }
                if let once {
                    let key = once.key ?? path
                    // Only a complete value can populate the client cache.
                    if includesWholeProp(path) {
                        metadata.onceProps[key] = .init(prop: path, expiration: once.expiration)
                    }
                    if cachedOnceKeys.contains(key) && !once.forceRefresh && !explicitlyRequests(path) { continue }
                }
                if let deferred = base as? DeferredProp, !isPartial {
                    metadata.deferredProps[deferred.groupName, default: []].append(path)
                    if !resetProps.contains(path) { merge?.plan.record(at: path, in: &metadata) }
                    continue
                }
                if base is OptionalProp && !explicitlyRequests(path) { continue }
            }
            let value: any Encodable & Sendable
            do {
                value = try await base.resolve(on: request)
            } catch {
                guard case .omit = (base as? DeferredProp)?.rescueStrategy else { throw error }
                if let once { metadata.onceProps.removeValue(forKey: once.key ?? path) }
                metadata.rescuedProps.append(path)
                continue
            }
            if includesWholeProp(path), !resetProps.contains(path) {
                merge?.plan.record(at: path, in: &metadata)
            }
            if let scroll = base as? ScrollProp, let source = value as? any Scrollable {
                var page = source.scrollMetadata
                page.reset = resetProps.contains(path)
                metadata.scrollProps[path] = page
                if includesWholeProp(path), !page.reset {
                    let intent = request.headers.first(name: "X-Inertia-Infinite-Scroll-Merge-Intent")
                    let direction: MergeDirection = intent == "prepend" ? .prepend : .append
                    metadata.merges[direction, default: []].insert(path + "." + scroll.wrapper)
                }
            }
            let json = try JSONDecoder().decode(JSONValue.self, from: encoder.encode(value))
            values[key] = always || !isPartial ? json : filter(json, path: path)
        }
        return values
    }

    private func filter(_ value: JSONValue, path: String) -> JSONValue {
        guard !includesWholeProp(path) else { return value }
        if case .array(let elements) = value {
            // Preserve the index addressed by the client when earlier elements are excluded.
            return .array(elements.enumerated().map { index, child in
                let childPath = path + "." + String(index)
                return includes(childPath) ? filter(child, path: childPath) : .null
            })
        }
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
    fileprivate var containsAlways: Bool {
        children.values.contains { $0 is AlwaysProp || ($0 as? ObjectProp)?.containsAlways == true }
    }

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
