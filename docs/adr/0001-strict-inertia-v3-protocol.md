# Strict Inertia v3 Protocol Only

This package strictly implements the Inertia.js v3 wire protocol—including `<script data-page="app" type="application/json">` initial page mounting, `data-inertia` head attributes, `sharedProps` key emission, `onceProps`, `scrollProps`, `flash`, and rescued deferred props—without maintaining backwards compatibility for Inertia v2's `<div id="app" data-page="...">` markup.

## Considered Options

- **Dual v2/v3 mode with legacy HTML toggle**: Adds configuration surface and dual rendering/testing paths for a superseded major version.
- **Strict v3 only**: Keeps the protocol layer, HTML escaping, and test suite focused on the current official specification without legacy branching.
