import Vapor

enum PrecognitionResult: Error {
    case success
    case invalid([String: String])

    func response() throws -> Response {
        var headers: HTTPHeaders = ["Precognition": "true", "Vary": "Precognition, X-Inertia"]
        switch self {
        case .success:
            headers.add(name: "Precognition-Success", value: "true")
            return Response(status: .noContent, headers: headers)
        case .invalid(let errors):
            headers.contentType = .json
            return try Response(status: .unprocessableEntity, headers: headers, body: .init(data: JSONEncoder().encode(["errors": errors])))
        }
    }
}

extension ValidationsError {
    func fieldMessages(matching fields: SelectedValidationFields? = nil) -> [String: String] {
        var messages: [String: String] = [:]
        func collect(_ failures: [any ValidatorResult], path: [String], parentMessage: String? = nil) {
            for case let failure as ValidationResult in failures where failure.isFailure {
                let field = path + [failure.key.stringValue]
                let key = field.joined(separator: ".")
                guard fields?.includes(key) != false else { continue }
                let message = parentMessage ?? failure.customFailureDescription
                if fields != nil || message == nil, let nested = failure.result as? ValidatorResults.Nested {
                    collect(nested.results, path: field, parentMessage: message)
                } else if fields != nil || message == nil, let nested = failure.result as? ValidatorResults.NestedEach {
                    for (index, results) in nested.results.enumerated() {
                        collect(results, path: field + [String(index)], parentMessage: message)
                    }
                } else if messages[key] == nil {
                    messages[key] = message ?? failure.failureDescription ?? "Invalid value"
                }
            }
        }
        collect(failures, path: [])
        return messages
    }
}

extension InertiaRequest {
    var isPrecognition: Bool { request.headers.first(name: "Precognition") == "true" }
    private var validationFields: SelectedValidationFields? {
        PropResolver.names(in: request.headers, header: "Precognition-Validate-Only").map(SelectedValidationFields.init)
    }

    public func validate<T: Validatable>(_ type: T.Type) throws {
        guard isPrecognition else { return try type.validate(content: request) }
        let fields = validationFields
        let rules = type.validations()
        let result = try fields?.validate(rules, on: request) ?? rules.validate(request: request)
        let errors = result.error?.fieldMessages(matching: fields) ?? [:]
        throw errors.isEmpty ? PrecognitionResult.success : PrecognitionResult.invalid(errors)
    }
}

private struct FieldFailure: ValidatorResult {
    let message: String
    var isFailure: Bool { true }
    var failureDescription: String? { message }
    var successDescription: String? { nil }
}

extension InertiaRequest {
    /// The closure receives nil for a full validation or the requested field paths
    /// for a partial check. It can use those paths to skip unrelated async work.
    public func validate(_ check: (Set<String>?) async throws -> [String: String]) async throws {
        let fields = isPrecognition ? validationFields : nil
        let errors: [String: String]
        do {
            errors = try await check(fields?.paths)
        } catch let error as ValidationsError where isPrecognition {
            errors = error.fieldMessages(matching: fields)
        }
        if isPrecognition {
            let selected = errors.filter { fields?.includes($0.key) ?? true }
            throw selected.isEmpty ? PrecognitionResult.success : PrecognitionResult.invalid(selected)
        }
        guard !errors.isEmpty else { return }
        // Construct a native ValidationsError through Vapor's public results API.
        var rules = Validations()
        for (key, message) in errors {
            rules.add(.key(key), result: FieldFailure(message: message), customFailureDescription: message)
        }
        try rules.validate(json: "{}").assert()
    }
}
