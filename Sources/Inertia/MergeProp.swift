import Vapor

/// Root and nested declarations can select additional nested merge paths.
public protocol SupportsMergePaths: Sendable {}

/// The default root append can be specialized before choosing a direction.
public enum RootMerge: SupportsMergePaths {}

/// Different nested paths can be appended or prepended independently.
public enum NestedMerge: SupportsMergePaths {}

/// A root merge with an explicit direction accepts matching and caching modifiers.
public enum DirectedMerge: Sendable {}

enum MergeDirection { case append, prepend, deep }

struct MergePlan: Sendable {
    var root = MergeDirection.append
    var nested = [String: MergeDirection]()
    var matches = Set<String>()

    func record(at path: String, in metadata: inout PropMetadata) {
        if nested.isEmpty {
            metadata.merges[root, default: []].insert(path)
        } else {
            for (suffix, direction) in nested {
                metadata.merges[direction, default: []].insert(path + "." + suffix)
            }
        }
        metadata.matchPropsOn.formUnion(matches.map { path + "." + $0 })
    }
}

protocol MergeDeclaration: InertiaProp {
    var base: any InertiaProp { get }
    var plan: MergePlan { get }
}

/// Controls how the client combines an incoming prop with its current value.
public struct MergeProp<Mode: Sendable>: OnceableProp, MergeDeclaration {
    let base: any InertiaProp
    var plan = MergePlan()

    public func resolve(on request: Request) async throws -> any Encodable & Sendable {
        try await base.resolve(on: request)
    }

    public func matchOn(_ paths: [String]) -> Self {
        var prop = self
        prop.plan.matches.formUnion(paths)
        return prop
    }

    public func matchOn(_ path: String) -> Self { matchOn([path]) }
}

extension MergeProp where Mode == RootMerge {
    public func prepend() -> MergeProp<DirectedMerge> { directed(.prepend) }
    public func deepMerge() -> MergeProp<DirectedMerge> { directed(.deep) }

    func directed(_ direction: MergeDirection) -> MergeProp<DirectedMerge> {
        var plan = self.plan
        plan.root = direction
        return MergeProp<DirectedMerge>(base: base, plan: plan)
    }
}

extension MergeProp where Mode: SupportsMergePaths {
    public func append(paths: [String]) -> MergeProp<NestedMerge> { nested(paths, .append) }
    public func prepend(paths: [String]) -> MergeProp<NestedMerge> { nested(paths, .prepend) }

    public func append(_ path: String, matchOn key: String? = nil) -> MergeProp<NestedMerge> {
        nested([path], .append, matchOn: key)
    }

    public func prepend(_ path: String, matchOn key: String? = nil) -> MergeProp<NestedMerge> {
        nested([path], .prepend, matchOn: key)
    }

    private func nested(_ paths: [String], _ direction: MergeDirection, matchOn key: String? = nil) -> MergeProp<NestedMerge> {
        var plan = self.plan
        for path in paths {
            plan.nested[path] = direction
            if let key { plan.matches.insert(path + "." + key) }
        }
        return MergeProp<NestedMerge>(base: base, plan: plan)
    }
}

extension InertiaProp where Self == MergeProp<RootMerge> {
    public static func merge(_ value: some Encodable & Sendable) -> Self {
        Self(base: ValueProp(value: value))
    }

    public static func merge(_ load: @escaping InertiaPropLoader) -> Self {
        Self(base: LazyProp(load: load))
    }

    public static func merge(_ load: @escaping @Sendable () async throws -> any Encodable & Sendable) -> Self {
        .merge { _ in try await load() }
    }
}

extension DeferredProp {
    public func merge() -> MergeProp<DirectedMerge> { MergeProp(base: self) }

    public func prepend() -> MergeProp<DirectedMerge> {
        MergeProp<RootMerge>(base: self).prepend()
    }

    public func deepMerge() -> MergeProp<DirectedMerge> {
        MergeProp<RootMerge>(base: self).deepMerge()
    }

    public func matchOn(_ paths: [String]) -> MergeProp<RootMerge> {
        MergeProp<RootMerge>(base: self).matchOn(paths)
    }

    public func matchOn(_ path: String) -> MergeProp<RootMerge> { matchOn([path]) }
}
