# Template-Engine Agnostic Root View

Core `Inertia` renders initial HTML responses through a `RootViewRenderer` protocol and ships a zero-dependency HTML/closure renderer, rather than depending directly on Leaf. Leaf integration (`#inertiaHead()` and `#inertia()` tags) lives in a separate optional `InertiaLeaf` product.

## Considered Options

- **Leaf as a hard dependency in core `Inertia`**: Convenient for Leaf-based apps, but forces LeafKit and template-engine dependencies onto Vapor apps using Elementary, HTMLKit, or custom HTML builders.
- **Protocol-based `RootViewRenderer` + separate `InertiaLeaf` target**: Keeps core `Inertia` lightweight and compatible with any Swift HTML rendering approach while still offering first-class Leaf ergonomics.
