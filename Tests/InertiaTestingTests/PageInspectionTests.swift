import Foundation
import Inertia
import InertiaTesting
import Testing
import VaporTesting

@Suite struct PageInspectionTests {
    @Test func inspectsPageObjectsFromEitherKindOfVisitAndRawData() async throws {
        try await withApp { app in
            app.inertia("welcome", component: "Welcome", props: ["greeting": .value("</script>")])
            for headers: HTTPHeaders in [[:], ["X-Inertia": "true"]] {
                try await app.testing().test(.GET, "/welcome", headers: headers) { res async throws in
                    let page = try AssertableInertia(res)
                    #expect(page.component == "Welcome")
                    #expect(page.url == "/welcome")
                    #expect(page.version == nil)
                    #expect(try page.decode(String.self, at: "props.greeting") == "</script>")
                    if headers.contains(name: "X-Inertia") {
                        let raw = try AssertableInertia(data: Data(res.body.readableBytesView))
                        #expect(raw.component == page.component)
                    }
                }
            }
        }
    }

    @Test func propAssertionsAreScopedAndReportTheFailingCallSite() async throws {
        try await withApp { app in
            app.inertia("profile", component: "Profile", props: [
                "people": .value([["name": "Ada"]]), "empty": .value(Optional<String>.none),
                "flag": .value(false),
            ])
            try await app.testing().test(.GET, "/profile", headers: ["X-Inertia": "true"]) { res async throws in
                res.assertInertia { page in
                    page.component("Profile").url("/profile").version(nil)
                        .has("empty").missing("absent").has("people", count: 1)
                        .has("people.0") { person in person.where("name", "Ada").missing("id") }
                        .where("people.0.name", "Ada")
                }
                let location = SourceLocation(fileID: #fileID, filePath: #filePath, line: #line, column: #column)
                withKnownIssue {
                    assertInertia(res) { $0.where("flag", 0, sourceLocation: location) }
                } matching: { issue in
                    issue.sourceLocation == location && issue.comments.contains { $0.rawValue.contains("props.flag") }
                }
            }
        }
    }

    @Test func assertsProtocolMetadataFromAnInitialVisit() async throws {
        struct Contacts: Scrollable {
            let data = ["Ada"]
            var scrollMetadata: ScrollPageMetadata {
                .init(pageName: "p", previousPage: nil, nextPage: "more", currentPage: "first")
            }
        }
        try await withApp { app in
            app.middleware.use(app.sessions.middleware)
            app.middleware.use(InertiaMiddleware())
            app.inertia.assetVersion = "v1"
            app.inertia.share(["user": .value("A")])
            app.get("contacts") { req in
                try req.inertia.withErrors(["name": "Required"], bag: "profile.edit")
                let props: InertiaProps = [
                    "contacts": .scroll(Contacts()),
                    "summary": .defer { 42 },
                    "countries": .once { ["AR"] },
                    "recent": .merge([1]).prepend().matchOn("id"),
                    "settings": .merge(["theme": "dark"]).deepMerge(),
                ]
                return req.inertia.render("Contacts", props: props)
                    .flash("notice", "Saved").encryptHistory().clearHistory().preserveFragment()
            }
            try await app.testing().test(.GET, "/contacts") { (res: TestingHTTPResponse) async in
                res.assertInertia { page in
                    page.version("v1").deferredProps(["default": ["summary"]])
                        .mergeProps(["contacts.data"]).prependProps(["recent"]).deepMergeProps(["settings"])
                        .matchPropsOn(["recent.id"]).sharedProps(["user"])
                        .onceProps(["countries": ["prop": "countries", "expiresAt": nil]])
                        .scrollProps(["contacts": Contacts().scrollMetadata])
                        .flash("notice", "Saved").errors(["name": "Required"], bag: "profile.edit")
                        .encryptHistory().clearHistory().preserveFragment()
                }
            }
        }
    }

    @Test func invalidResponsesReportTheReasonAtTheCallSiteAndSkipTheClosure() async throws {
        try await withApp { app in
            let validJSON = #"{"component":"Home","props":{},"url":"/","version":null}"#
            app.get("ordinary") { _ in
                Response(headers: ["Content-Type": "application/json"], body: .init(string: validJSON))
            }
            app.get("malformed") { _ in
                Response(headers: ["Content-Type": "application/json", "X-Inertia": "true"], body: .init(string: "{"))
            }
            app.get("missing-version") { _ in
                Response(headers: ["Content-Type": "application/json", "X-Inertia": "true"],
                         body: .init(string: #"{"component":"Home","props":{},"url":"/"}"#))
            }
            app.get("ordinary-html") { _ in
                Response(headers: ["Content-Type": "text/html"], body: .init(string: "<h1>Hello</h1>"))
            }
            for (path, reason) in [("ordinary", "X-Inertia"), ("malformed", "JSON"),
                                   ("missing-version", "version"), ("ordinary-html", "script")] {
                try await app.testing().test(.GET, "/\(path)") { res async in
                    let callLine = #line + 2
                    withKnownIssue {
                        res.assertInertia { _ in Issue.record("Unexpected inspection") }
                    } matching: { issue in
                        issue.sourceLocation?.line == callLine && issue.sourceLocation?.fileID == #fileID
                            && issue.comments.contains { $0.rawValue.contains(reason) }
                    }
                }
            }
        }
    }

    @Test func findsThePageScriptByItsAttributesInTheRootView() async throws {
        try await withApp { app in
            app.inertia.rootViewRenderer = HTMLRootViewRenderer { context, _ in
                let script = context.pageScriptTag.replacingOccurrences(
                    of: #"<script data-page="app" type="application/json">"#,
                    with: #"<SCRIPT nonce="a>b" type='application/json' data-page=app>"#
                )
                return """
                <!doctype html><body>
                <!-- <script data-page="app" type="application/json">{}</script> -->
                <script data-page="other" type="application/json">{}</script>
                \(script)\(context.appMountElement)</body>
                """
            }
            app.inertia("welcome", component: "Home")
            try await app.testing().test(.GET, "/welcome") { (res: TestingHTTPResponse) async throws in
                #expect(try AssertableInertia(res).component == "Home")
            }
        }
    }
}
