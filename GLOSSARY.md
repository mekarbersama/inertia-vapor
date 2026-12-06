# Inertia for Vapor

The server-side domain model for an Inertia.js v3 adapter on Vapor, governing how pages, props, transient state, and navigation responses flow between a Swift backend and a client-side SPA.

## Visits & Responses

**Page Object**:
The structured payload representing a single rendered page—its frontend component name, resolved **Props**, target URL, **Asset Version**, and protocol metadata.
_Avoid_: Page payload, response DTO, view model

**Visit**:
A navigation request from the browser to the server that resolves to a **Page Object** or a redirect.
_Avoid_: Navigation, route hit

**Initial Visit**:
A full-document browser **Visit** that renders the **Root View** with the **Page Object** embedded for client boot.
_Avoid_: Cold load, SSR request

**Inertia Visit**:
An asynchronous client-router **Visit** expecting a JSON **Page Object** rather than a full HTML document.
_Avoid_: AJAX request, XHR navigation

**Partial Reload**:
An **Inertia Visit** targeting the current page component that requests only an explicit subset of **Props** (or excludes specific **Props**).
_Avoid_: Incremental fetch, fragment reload

**Instant Visit**:
A client-side **Visit** that immediately swaps to the target component before the server responds, relying on server-advertised **Shared Prop** keys to retain shared state during the transition.
_Avoid_: Optimistic navigation, speculative visit

**Root View**:
The full HTML shell document rendered on an **Initial Visit**, responsible for loading frontend assets and mounting the embedded **Page Object**.
_Avoid_: Layout, base template

**View Data**:
Server-only template values passed to the **Root View** on an **Initial Visit** that are never serialized into the **Page Object**.
_Avoid_: Root props, template context

**SSR Gateway**:
An optional bridge that sends a **Page Object** to an external JavaScript renderer to pre-render HTML markup for an **Initial Visit**, falling back to client-side rendering on failure.
_Avoid_: SSR proxy, Node bridge

**Asset Version**:
An opaque identifier representing the currently deployed frontend bundle, used to detect stale clients and force a full browser reload on mismatch.
_Avoid_: Cache key, build hash

**External Redirect**:
A redirect instructing the client to leave the Inertia router and perform a full browser navigation to a target URL.
_Avoid_: Hard redirect, location response

## Props

**Prop**:
A named data entry resolved on the server and passed to the frontend component inside the **Page Object**.
_Avoid_: Field, attribute, view variable

**Shared Prop**:
A **Prop** registered globally or per-request that is automatically included on every rendered **Page Object** unless overridden by a page-specific **Prop**.
_Avoid_: Global data, context variable

**Always Prop**:
A **Prop** that is always evaluated and included in the **Page Object**, even during a **Partial Reload** that does not request it.
_Avoid_: Required prop, sticky prop

**Optional Prop**:
A **Prop** omitted on standard **Visits** and evaluated only when explicitly requested by a **Partial Reload**.
_Avoid_: Lazy prop

**Deferred Prop**:
A **Prop** omitted from the initial **Page Object** and fetched automatically by the client in a follow-up **Partial Reload** grouped by deferral group name, optionally defining a rescue fallback if evaluation fails.
_Avoid_: Async prop, background prop

**Merge Prop**:
A **Prop** whose incoming value during a **Partial Reload** is combined with (appended, prepended, or deep-merged into) existing client state rather than replacing it, unless reset.
_Avoid_: Accumulating prop, append prop

**Once Prop**:
A **Prop** cached by the client across subsequent **Visits** so the server can skip evaluating and sending it until it expires or is explicitly refreshed.
_Avoid_: Cached prop, singleton prop

**Scroll Prop**:
A paginated **Merge Prop** paired with pagination cursor/page metadata so the client can drive infinite scrolling in either direction.
_Avoid_: Paginated prop, infinite prop

## Transient State & Security

**Flash Data**:
One-time data attached to a **Page Object** outside **Props** that survives a redirect, is delivered once, and is excluded from browser history state.
_Avoid_: Toast, session message, flash prop

**Error Bag**:
A named namespace for scoping validation errors inside a **Page Object** when multiple forms coexist on the same page.
_Avoid_: Error group, validation scope

**History Encryption**:
A per-page or global directive instructing the client to encrypt **Page Object** snapshots stored in browser history, paired with a signal to invalidate prior history keys.
_Avoid_: Session encryption, state privacy

**Precognition**:
A live form-validation protocol where the server validates incoming request fields without executing the route's side effects, returning success or field-level validation errors before final submission.
_Avoid_: Live validation, preflight check
