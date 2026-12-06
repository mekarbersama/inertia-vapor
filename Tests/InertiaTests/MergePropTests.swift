import Foundation
import Inertia
import Testing
import VaporTesting

@Suite struct MergePropTests {
    @Test func mergePropsDescribeRootAndNestedStrategiesAndResetIndependently() async throws {
        try await withApp(configure: { app in
            app.get("feed") { req in
                req.inertia.render("Feed", props: [
                    "events": .merge([1]),
                    "recent": .merge { _ in [2] }.prepend(),
                    "thread": .merge { ["replies": [3]] }.deepMerge().matchOn("replies.id"),
                    "feed.sections": .merge(["current": [4], "past": [5], "featured": [6]])
                        .append("current", matchOn: "id").prepend(paths: ["past"]).append(paths: ["featured"]),
                ])
            }
        }) { app in
            for reset in [false, true] {
                var headers: HTTPHeaders = ["X-Inertia": "true", "X-Inertia-Partial-Component": "Feed"]
                if reset { headers.add(name: "X-Inertia-Reset", value: "thread, feed.sections") }
                try await app.testing().test(.GET, "/feed", headers: headers) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    #expect(page["mergeProps"] as? [String] == (reset ? ["events"] : ["events", "feed.sections.current", "feed.sections.featured"]))
                    #expect(page["prependProps"] as? [String] == (reset ? ["recent"] : ["feed.sections.past", "recent"]))
                    #expect(page["deepMergeProps"] as? [String] == (reset ? nil : ["thread"]))
                    #expect(page["matchPropsOn"] as? [String] == (reset ? nil : ["feed.sections.current.id", "thread.replies.id"]))
                    let props = try #require(page["props"] as? [String: Any])
                    #expect(props["thread"] as? [String: [Int]] == ["replies": [3]])
                }
            }
        }
    }

    @Test func deferredMergeStrategiesAndOnceCachingSurviveComposition() async throws {
        try await withApp(configure: { app in
            app.get("feed") { req in
                let props: InertiaProps = [
                    "events": .defer { [1] }.group("feed").merge().matchOn("id"),
                    "recent": .defer { [2] }.prepend(),
                    "thread": .defer { [3] }.deepMerge(),
                    "items": .defer { [4] }.matchOn("code"),
                    "catalog": .merge([5]).once(as: "catalog:v1"),
                    "broken": .defer { throw Abort(.serviceUnavailable) }.rescue().merge(),
                ]
                return req.inertia.render("Feed", props: props)
            }
        }) { app in
            for (partial, cached) in [(false, false), (false, true), (true, true)] {
                var headers: HTTPHeaders = ["X-Inertia": "true"]
                if cached { headers.add(name: "X-Inertia-Except-Once-Props", value: "catalog:v1") }
                if partial { headers.add(name: "X-Inertia-Partial-Component", value: "Feed") }
                try await app.testing().test(.GET, "/feed", headers: headers) { res async throws in
                    let page = try #require(JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
                    let groups = page["deferredProps"] as? [String: [String]]
                    #expect(groups?["feed"] == (partial ? nil : ["events"]))
                    var merges = ["events", "items"]
                    if !partial { merges.append("broken") }
                    if !cached { merges.append("catalog") }
                    #expect(page["mergeProps"] as? [String] == merges.sorted())
                    #expect(page["prependProps"] as? [String] == ["recent"])
                    #expect(page["deepMergeProps"] as? [String] == ["thread"])
                    #expect(page["matchPropsOn"] as? [String] == ["events.id", "items.code"])
                    let once = try #require(page["onceProps"] as? [String: [String: Any]])
                    #expect(once["catalog:v1"]?["prop"] as? String == "catalog")
                    let values = try #require(page["props"] as? [String: Any])
                    #expect(values["catalog"] as? [Int] == (cached ? nil : [5]))
                    #expect(values["events"] as? [Int] == (partial ? [1] : nil))
                    #expect(page["rescuedProps"] as? [String] == (partial ? ["broken"] : nil))
                }
            }
        }
    }
}
