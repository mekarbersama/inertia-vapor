# Module Naming Without Swift Module-Type Shadowing

The Swift package exposes three library products—`Inertia`, `InertiaLeaf`, and `InertiaTesting`—following Vapor's convention where `*Kit` denotes framework-agnostic cores while Vapor-integrated libraries omit the suffix (`Leaf`, `Fluent`, `JWT`). To avoid Swift's module/type name-shadowing bug, the `Inertia` module intentionally defines no top-level type named `Inertia`, exposing `app.inertia`, `req.inertia`, and `InertiaProp` instead.

## Considered Options

- **`InertiaKit` module with a top-level `Inertia` namespace type**: Avoids module shadowing, but contradicts Vapor's `*Kit` naming convention since this library directly depends on Vapor.
- **`Inertia` module with a top-level `Inertia` struct/enum**: Triggers Swift cross-module symbol lookup failures whenever external code references nested types under `Inertia`.

## Consequences

All static prop constructors live on `InertiaProp` (usable via dot-shorthand such as `.defer { ... }` inside `[String: InertiaProp]`), and request/application APIs hang off `req.inertia` and `app.inertia`.
