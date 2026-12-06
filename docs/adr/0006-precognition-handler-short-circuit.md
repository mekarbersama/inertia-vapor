# Precognition Short-Circuiting via Handler Validation

Because Vapor routes typically run `Validatable` checks inside the route handler rather than in pre-controller middleware, `req.inertia.validate(...)` handles Precognition requests by throwing an internal `PrecognitionSuccess` short-circuit error when validation succeeds under `Precognition: true`. `InertiaMiddleware` intercepts this signal and returns `204 No Content` (`Precognition: true`, `Precognition-Success: true`) before any subsequent database writes or side effects in the handler can execute.

## Considered Options

- **Per-route generic `PrecognitionMiddleware<T: Validatable>`**: Mirrors Laravel's middleware-first flow, but forces Vapor developers to register separate validation middleware on every route and decode request payloads twice.
- **Throwing an internal short-circuit from `req.inertia.validate(...)`**: Keeps validation at the top of the route handler where Vapor developers expect it while guaranteeing side-effect-free live validation.

## Consequences

`InertiaMiddleware` must wrap routes using Precognition so the internal `PrecognitionSuccess` signal is always converted into a `204` response rather than leaking as an unhandled error.
