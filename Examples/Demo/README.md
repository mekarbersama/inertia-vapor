# Inertia Kitchen Sink for Vapor

This standalone Swift package runs the official Inertia v3 Vue Kitchen Sink with Vapor. It seeds a local SQLite database on first launch. Log in as `test@example.com` with password `password` to explore the CRM and feature pages.

## Development

Install Swift 6, Node 24 and pnpm 11. Run the following from the repository root.

```sh
cd Examples/Demo
cp .env.example .env
pnpm install --frozen-lockfile
pnpm run dev --host 127.0.0.1 --port 5173 --strictPort
```

In a second terminal, run the backend.

```sh
cd Examples/Demo
swift run Demo serve --hostname 127.0.0.1 --port 8080
```

Open [the demo](http://127.0.0.1:8080). The backend reads the Vite dev server URL from `public/hot`. The Vue app connects to Vapor on the same origin for live votes, reactions, ticks and demo reset notifications. If you change the backend host or port, update the matching `VITE_REVERB_*` values in `.env` and restart Vite.

## Production assets and SSR

Stop Vite, then run the following from `Examples/Demo`.

```sh
pnpm run build
swift run -c release Demo serve --hostname 127.0.0.1 --port 8080
```

Vapor serves the hashed JavaScript and CSS from `public/build` and uses the manifest hash as the Asset Version. If Vite was interrupted and left a stale `public/hot`, remove that file before running with a production build.

For optional development SSR, keep Vite running and start Vapor with the development renderer endpoint.

```sh
INERTIA_SSR_URL=http://127.0.0.1:5173/__inertia_ssr swift run Demo serve
```

For production SSR, build both bundles, then run the JavaScript renderer.

```sh
pnpm run build:ssr
node bootstrap/ssr/app.js
```

Start Vapor from a separate terminal in `Examples/Demo`.

```sh
INERTIA_SSR_URL=http://127.0.0.1:13714/render swift run -c release Demo serve
```

The SSR endpoint is a server-to-server service. Keep it on a private network when deploying. Vapor falls back to the client-rendered shell if the renderer is unavailable. The Big Integers showcase uses client rendering so the browser can revive its 64-bit integer before rendering the component. In development SSR, Vue reports a style mismatch for the Deferred Props loading placeholders because the upstream component chooses their widths with `Math.random()` during rendering.

## Data and tests

The database defaults to `demo.sqlite` in the working directory. Set `DEMO_DATABASE` to choose a different path. To deliberately restore the seed data while keeping the local database, run `swift run Demo demo:reset`.

```sh
swift test
pnpm run types:check
```

The Swift tests exercise the controllers through VaporTesting and InertiaTesting with a temporary SQLite database for each test. They can run before installing the frontend dependencies.

## Frontend source

Vue pages, TypeScript, CSS, public images, package metadata, lockfile and Vite configuration come from the official demo at commit `100e61af962ec255d5c0da46d3ba601978d373a5`. The upstream project declares the MIT license in its Composer manifest. [Official Kitchen Sink source](https://github.com/inertiajs/demo-v3/tree/100e61af962ec255d5c0da46d3ba601978d373a5)

The checked-in Wayfinder route helpers and model types were generated from the same revision using the pinned Composer dependencies, migrated SQLite schema and `php artisan wayfinder:generate`. Their paths are checkout-independent, the method union includes QUERY and persisted dashboard activity timestamps have a non-null type. PHP and Composer are only needed to regenerate these files. The Vue source links retain their upstream Laravel controller paths. The corresponding Swift controllers are under `Sources/Demo/CRM` and `Sources/Demo/Features`.
