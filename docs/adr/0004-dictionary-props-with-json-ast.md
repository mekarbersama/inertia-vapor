# Dictionary-Based Props With Internal JSON AST

Page and shared props are represented canonically as `[String: InertiaProp]` with distinct, type-safe prop combinators (`DeferredProp`, `OptionalProp`, `MergeProp`, `OnceProp`, `ScrollProp`, `AlwaysProp`), plus a convenience overload accepting plain `Encodable & Sendable` structs. During response resolution, excluded lazy/conditional closures are skipped before included values are encoded into an internal `JSONValue` tree so dot-notation partial reload filtering and shared-prop deep merging work uniformly across both dictionaries and structs.

## Considered Options

- **Strictly-typed `InertiaPage` protocols or Swift macros**: Provides compile-time page schemas, but introduces heavy macro dependencies and fights Inertia's dynamic per-key partial reloads, dot-notation `only`/`except` paths, and middleware-merged shared props.
- **Unvalidated flat prop wrapper**: Simpler internally, but permits contradictory runtime modifier combinations (such as `always` + `defer`).

## Consequences

Invalid prop modifier combinations fail at compile time, while runtime partial-reload path filtering and `Encodable` struct merging share a single uniform resolution pipeline.
