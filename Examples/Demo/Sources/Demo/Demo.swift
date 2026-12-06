import Fluent
import FluentSQLiteDriver
import Foundation
import Inertia
import Vapor

@main
enum Demo {
    static func main() async throws {
        var environment = try Environment.detect()
        try LoggingSystem.bootstrap(from: &environment)
        let app = try await Application.make(environment)
        do {
            let directory = app.directory.workingDirectory
            try await configure(app, publicDirectory: directory + "public/",
                                databasePath: Environment.get("DEMO_DATABASE") ?? directory + "demo.sqlite",
                                developmentURL: Environment.get("VITE_DEV_SERVER"),
                                ssrURL: Environment.get("INERTIA_SSR_URL"))
            try await app.execute()
        } catch {
            try? await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    static func configure(
        _ app: Application, publicDirectory: String, databasePath: String,
        developmentURL: String? = nil, ssrURL: String? = nil
    ) async throws {
        let directory = URL(fileURLWithPath: publicDirectory, isDirectory: true)
        let assets = ViteAssets(manifest: directory.appendingPathComponent("build/manifest.json"),
                                hotFile: directory.appendingPathComponent("hot"),
                                devServerURL: developmentURL.flatMap(URL.init(string:)))
        app.databases.use(.sqlite(.file(databasePath)), as: .sqlite)
        app.migrations.add(CreateDemoUser())
        app.migrations.add(SessionRecord.migration)
        app.migrations.add(CreateContacts())
        app.migrations.add(ExpandCRM())
        app.migrations.add(CreateLiveData())
        app.migrations.add(PreserveContactIDs())
        try await app.autoMigrate()

        let live = LiveHub()
        app.lifecycle.use(LiveLifecycle(hub: live))
        app.asyncCommands.use(DemoReset(), as: "demo:reset")
        let secureCookies = app.environment == .production
        app.sessions.use { DemoSessionDriver(fluent: $0.fluent.sessions.driver()) }
        app.sessions.configuration.cookieFactory = { session in
            .init(string: session.string, isSecure: secureCookies, isHTTPOnly: true)
        }

        app.inertia.assetVersion = .viteManifest(assets)
        if let ssrURL {
            // This page's BigInt revival happens when the browser reads its hydration script.
            let endpoint = URI(string: ssrURL)
            // The Vite dev server compiles Vue modules on its first SSR request.
            let timeout: Duration = endpoint.path == "/__inertia_ssr" ? .seconds(15) : .seconds(2)
            app.inertia.ssr = .init(endpoint: endpoint, timeout: timeout, routeFilter: {
                $0.url.path != "/features/data-loading/big-integers"
            })
        }
        app.inertia.rootViewRenderer = HTMLRootViewRenderer { context, request in
            let tags = try await assets.tags(for: ["resources/js/app.ts"], on: request)
            return """
            <!doctype html>
            <html lang="en">
            <head>
                <meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1">
                <link rel="icon" href="/favicon.ico">
                <link rel="apple-touch-icon" href="/apple-touch-icon.png">
                \(tags)
                \(context.ssrHead.isEmpty ? "<title>Inertia Kitchen Sink</title>" : context.ssrHead)
            </head>
            <body class="font-sans antialiased">\(context.pageScriptTag)\(context.appMountElement)</body>
            </html>
            """
        }
        app.inertia.configurePage = ShowcaseMetadata.configure
        app.inertia.onError = { @Sendable request, status in
            request.inertia.render("ErrorPage", props: ["status": .value(status.code)])
        }

        app.middleware.use(FileMiddleware(publicDirectory: publicDirectory))
        app.middleware.use(DemoSessionCookies(secure: secureCookies))
        app.middleware.use(app.sessions.middleware)
        app.middleware.use(InertiaMiddleware())
        app.middleware.use(DemoSessionAuth(live: live))
        try app.register(collection: AuthRoutes(live: live))
        app.get { $0.redirect(to: "/login") }

        let protected = app.grouped(DemoRequiresLogin())
        try protected.register(collection: ContactsRoutes())
        try protected.register(collection: OrganizationsRoutes())
        try protected.register(collection: DashboardRoutes())
        try protected.register(collection: DataLoading())
        try protected.register(collection: Forms())
        try protected.register(collection: Navigation())
        try protected.register(collection: Prefetching())
        try protected.register(collection: State())
        try protected.register(collection: Layouts())
        try protected.register(collection: Events())
        try protected.register(collection: Errors())
        try protected.register(collection: HTTP())
        try protected.register(collection: LiveProps(hub: live))

        protected.get("app", ":key") { req -> Response in
            guard req.parameters.get("key") == (Environment.get("VITE_REVERB_APP_KEY") ?? "kitchen-sink-key"),
                  let origin = req.headers.first(name: .origin).flatMap(URLComponents.init(string:)),
                  let host = req.headers.first(name: .host),
                  ["http", "https"].contains(origin.scheme), origin.user == nil, origin.password == nil,
                  let authority = URLComponents(string: "\(origin.scheme ?? "")://\(host)"),
                  origin.host?.lowercased() == authority.host?.lowercased(),
                  origin.port == authority.port,
                  let session = req.session.id
            else { throw Abort(.forbidden) }
            return req.webSocket(maxFrameSize: 1024) { _, socket in
                live.connect(socket, session: session)
            }
        }
    }
}
