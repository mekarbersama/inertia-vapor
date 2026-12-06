import Testing

extension AssertableInertia {
    @discardableResult
    public func deferredProps(_ expected: [String: [String]], sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("deferredProps", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func mergeProps(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("mergeProps", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func prependProps(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("prependProps", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func deepMergeProps(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("deepMergeProps", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func matchPropsOn(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("matchPropsOn", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func onceProps(_ expected: some Encodable, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("onceProps", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func scrollProps(_ expected: some Encodable, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("scrollProps", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func sharedProps(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("sharedProps", equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func flash(_ path: String, _ expected: some Encodable, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("flash." + path, equals: expected, sourceLocation: sourceLocation)
    }

    /// Compare the errors object, or just the named error bag.
    @discardableResult
    public func errors(_ expected: [String: String], bag: String? = nil, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("props.errors", key: bag, equals: expected, sourceLocation: sourceLocation)
    }

    @discardableResult
    public func encryptHistory(_ expected: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("encryptHistory", equals: expected, defaultValue: .boolean(false), sourceLocation: sourceLocation)
    }

    @discardableResult
    public func clearHistory(_ expected: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("clearHistory", equals: expected, defaultValue: .boolean(false), sourceLocation: sourceLocation)
    }

    @discardableResult
    public func preserveFragment(_ expected: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        check("preserveFragment", equals: expected, defaultValue: .boolean(false), sourceLocation: sourceLocation)
    }
}
