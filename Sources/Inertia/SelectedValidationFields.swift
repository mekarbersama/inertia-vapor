import Vapor

/// Vapor's Validations does not expose its rule list. Apply the selection to the
/// input decoder, so validators never receive values for unrelated fields.
struct SelectedValidationFields: Sendable {
    let paths: Set<String>

    func includes(_ path: String) -> Bool {
        paths.contains { $0 == path || $0.hasPrefix(path + ".") || path.hasPrefix($0 + ".") }
    }

    private struct Input: Sendable {
        let fields: SelectedValidationFields
        let rules: Validations
    }

    private static let inputKey = CodingUserInfoKey(rawValue: "inertia.precognition.validation")!

    private struct Result: Decodable {
        let validations: ValidationsResult

        init(from decoder: any Decoder) throws {
            guard let input = decoder.userInfo[inputKey] as? Input else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing Precognition validation rules"))
            }
            validations = try input.rules.validate(SelectionDecoder(base: decoder, fields: input.fields, path: []))
        }
    }

    func validate(_ rules: Validations, on request: Request) throws -> ValidationsResult {
        guard let type = request.headers.contentType, let body = request.body.data else {
            throw Abort(.unprocessableEntity, reason: "Validation requires a request body and content type")
        }
        let decoder = try ContentConfiguration.global.requireDecoder(for: type)
        return try decoder.decode(Result.self, from: body, headers: request.headers,
                                  userInfo: [Self.inputKey: Input(fields: self, rules: rules)]).validations
    }
}

private struct SelectionDecoder: Decoder {
    let base: any Decoder
    let fields: SelectedValidationFields
    let path: [String]
    var codingPath: [any CodingKey] { base.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { base.userInfo }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        try KeyedDecodingContainer(SelectedKeys(base: base.container(keyedBy: type), parent: self))
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try SelectedElements(base: base.unkeyedContainer(), parent: self)
    }

    func singleValueContainer() throws -> any SingleValueDecodingContainer { try base.singleValueContainer() }

    func child(_ decoder: any Decoder, key: String) -> Self {
        Self(base: decoder, fields: fields, path: path + [key])
    }
}

private struct SelectedKeys<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let base: KeyedDecodingContainer<Key>
    let parent: SelectionDecoder
    var codingPath: [any CodingKey] { base.codingPath }
    var allKeys: [Key] { base.allKeys.filter(contains) }

    func contains(_ key: Key) -> Bool {
        parent.fields.includes((parent.path + [key.stringValue]).joined(separator: ".")) && base.contains(key)
    }

    func decodeNil(forKey key: Key) throws -> Bool { try base.decodeNil(forKey: key) }
    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T { try base.decode(type, forKey: key) }
    func superDecoder() throws -> any Decoder { try base.superDecoder() }
    func superDecoder(forKey key: Key) throws -> any Decoder {
        try parent.child(base.superDecoder(forKey: key), key: key.stringValue)
    }
    func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type, forKey key: Key) throws -> KeyedDecodingContainer<Nested> {
        try superDecoder(forKey: key).container(keyedBy: type)
    }
    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        try superDecoder(forKey: key).unkeyedContainer()
    }
}

private struct SelectedElements: UnkeyedDecodingContainer {
    var base: any UnkeyedDecodingContainer
    let parent: SelectionDecoder
    var codingPath: [any CodingKey] { base.codingPath }
    var currentIndex: Int { base.currentIndex }
    var count: Int? { base.count }
    var isAtEnd: Bool { base.isAtEnd }
    mutating func decodeNil() throws -> Bool { try base.decodeNil() }
    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T { try base.decode(type) }
    mutating func superDecoder() throws -> any Decoder {
        let index = currentIndex
        return try parent.child(base.superDecoder(), key: String(index))
    }
    mutating func nestedContainer<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        try superDecoder().container(keyedBy: type)
    }
    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try superDecoder().unkeyedContainer()
    }
}
