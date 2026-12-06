import Foundation

struct PropMetadata: Encodable, Sendable {
    var deferredProps = [String: [String]]()

    struct Once: Encodable, Sendable {
        let prop: String
        let expiration: Date?

        private enum CodingKeys: CodingKey { case prop, expiresAt }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(prop, forKey: .prop)
            let milliseconds = expiration.map { ($0.timeIntervalSince1970 * 1000).rounded(.down) }
            try container.encode(milliseconds, forKey: .expiresAt)
        }
    }

    var onceProps = [String: Once]()
    var rescuedProps = [String]()

    var merges = [MergeDirection: Set<String>]()
    var matchPropsOn = Set<String>()
    var scrollProps = [String: ScrollPageMetadata]()

    private enum CodingKeys: CodingKey {
        case deferredProps, rescuedProps, onceProps, mergeProps, prependProps, deepMergeProps, matchPropsOn, scrollProps
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(merges[.append]?.sorted(), forKey: .mergeProps)
        try container.encodeIfPresent(merges[.prepend]?.sorted(), forKey: .prependProps)
        try container.encodeIfPresent(merges[.deep]?.sorted(), forKey: .deepMergeProps)
        if !matchPropsOn.isEmpty { try container.encode(matchPropsOn.sorted(), forKey: .matchPropsOn) }
        if !scrollProps.isEmpty { try container.encode(scrollProps, forKey: .scrollProps) }
        if !onceProps.isEmpty {
            try container.encode(onceProps, forKey: .onceProps)
        }
        if !rescuedProps.isEmpty {
            try container.encode(rescuedProps.sorted(), forKey: .rescuedProps)
        }
        if !deferredProps.isEmpty {
            try container.encode(deferredProps.mapValues { $0.sorted() }, forKey: .deferredProps)
        }
    }
}
