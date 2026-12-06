import Vapor

public protocol InertiaProp: Sendable {
    func resolve(on request: Request) async throws -> any Encodable & Sendable
}

public struct ValueProp<Value: Encodable & Sendable>: InertiaProp {
    let value: Value

    public func resolve(on request: Request) async throws -> any Encodable & Sendable {
        value
    }
}

extension InertiaProp {
    public static func value<T: Encodable & Sendable>(_ value: T) -> Self where Self == ValueProp<T> {
        ValueProp(value: value)
    }
}
