import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct ScrollPropTests {
    private struct NumberedPage: Scrollable {
        let data: [Int]
        var scrollMetadata: ScrollPageMetadata {
            .init(pageName: "page", previousPage: nil, nextPage: 2, currentPage: 1)
        }
    }

    private struct CursorPage: Scrollable {
        let records: [String]
        var scrollMetadata: ScrollPageMetadata {
            .init(pageName: "cursor", previousPage: "before", nextPage: nil, currentPage: "007")
        }
    }

    @Test func scrollPropsRespectMergeIntentAndResetWithNumericPagesAndStringCursors() async throws {
        try await withApp(configure: { app in
            app.get("search") { req in
                let props: InertiaProps = [
                    "contacts": .scroll(NumberedPage(data: [1, 2])),
                    "directory.members": .scroll(wrapper: "records") { _ in CursorPage(records: ["a"]) },
                ]
                return req.inertia.render("Search", props: props)
            }
        }) { app in
            for intent in ["", "append", "prepend"] {
                var headers: HTTPHeaders = ["X-Inertia": "true"]
                if !intent.isEmpty {
                    headers.add(name: "X-Inertia-Infinite-Scroll-Merge-Intent", value: intent)
                    headers.add(name: "X-Inertia-Partial-Component", value: "Search")
                }
                let reset = intent == "append"
                if reset { headers.add(name: "X-Inertia-Reset", value: "directory.members") }
                try await app.testing().test(.GET, "/search", headers: headers) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    let scroll = try #require(page["scrollProps"] as? [String: [String: Any]])
                    let numbered = try #require(scroll["contacts"])
                    #expect(numbered["previousPage"] is NSNull)
                    #expect(numbered["nextPage"] as? Int == 2)
                    #expect(numbered["currentPage"] as? Int == 1)
                    #expect(numbered["pageName"] as? String == "page")
                    #expect(numbered["reset"] as? Bool == false)
                    let cursor = try #require(scroll["directory.members"])
                    #expect(cursor["previousPage"] as? String == "before")
                    #expect(cursor["nextPage"] is NSNull)
                    #expect(cursor["currentPage"] as? String == "007")
                    #expect(cursor["pageName"] as? String == "cursor")
                    #expect(cursor["reset"] as? Bool == reset)
                    let paths = reset ? ["contacts.data"] : ["contacts.data", "directory.members.records"]
                    #expect(page["mergeProps"] as? [String] == (intent == "prepend" ? nil : paths))
                    #expect(page["prependProps"] as? [String] == (intent == "prepend" ? paths : nil))
                    let values = try #require(page["props"] as? [String: Any])
                    #expect(values["contacts"] as? [String: [Int]] == ["data": [1, 2]])
                    #expect(values["directory"] as? [String: [String: [String]]] == ["members": ["records": ["a"]]])
                }
            }
        }
    }
}
