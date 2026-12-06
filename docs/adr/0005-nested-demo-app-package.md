# Standalone Nested Swift Package for the Demo Application

The ported official Inertia v3 Kitchen Sink demo application lives in a separate nested Swift package at `Examples/Demo/` (with its own `Package.swift` referencing `path: "../.."`), rather than as an executable target in the root `Package.swift`.

## Considered Options

- **Executable target in root `Package.swift`**: Simpler single-manifest layout, but SwiftPM resolves and fetches every dependency declared in a root `Package.swift` for all downstream consumers—forcing Fluent, SQLite, and demo dependencies onto every app importing `Inertia`.
- **Nested `Examples/Demo/Package.swift`**: Keeps the root library dependency graph minimal while still allowing full end-to-end verification against the unmodified Vue 3 demo frontend in the same repository.
