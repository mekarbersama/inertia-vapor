import Fluent
import Foundation
import InertiaTesting
import Testing
import VaporTesting
@testable import Demo

@Suite struct FeatureTests {
    @Test func deferredReportAdvertisesGroupsAndAllowsRetryAfterRescue() async throws {
        try await withDemo { app in
            var headers = try await login(app)
            let path = "/features/data-loading/deferred-props"
            let component = "Features/DataLoading/DeferredProps"
            let first = try await app.sendRequest(.GET, path, headers: headers)
            first.assertInertia {
                $0.component(component).where("quickStat", "Loaded instantly").missing("flakyReport")
                    .deferredProps(["default": ["flakyReport", "slowStats"], "heavy": ["heavyData"]])
            }
            headers.add(name: "X-Inertia-Partial-Component", value: component)
            headers.add(name: "X-Inertia-Partial-Data", value: "flakyReport")
            let failed = try await app.sendRequest(.GET, path, headers: headers)
            try failed.assertInertia {
                $0.missing("flakyReport").missing("quickStat")
                let rescued = try $0.decode([String].self, at: "rescuedProps")
                #expect(rescued == ["flakyReport"])
            }
            headers.add(name: "X-Force-Success", value: "true")
            let retry = try await app.sendRequest(.GET, path, headers: headers)
            retry.assertInertia { $0.has("flakyReport.value").missing("slowStats") }
        }
    }
}

extension FeatureTests {
    @Test func precognitionChecksOnlySelectedFieldsBeforeTheAccountSubmission() async throws {
        try await withDemo { app in
            let client = try app.testing()
            let headers = try await login(app)
            let path = "/features/forms/precognition"
            var preview = headers
            preview.add(name: "Precognition", value: "true")
            preview.add(name: "Precognition-Validate-Only", value: "email")
            let invalid = try await client.sendRequest(.POST, path, headers: preview) {
                try $0.content.encode(["email": "invalid"])
            }
            #expect(invalid.status == .unprocessableEntity)
            let errors = try invalid.content.get([String: String].self, at: "errors")
            #expect(errors == ["email": "The email field must be a valid email address."])
            let validated = try await client.sendRequest(.POST, path, headers: preview) {
                try $0.content.encode(["email": "demo@example.com"])
            }
            #expect(validated.status == .noContent)
            #expect(validated.headers.first(name: "Precognition-Success") == "true")
            let submitted = try await client.sendRequest(.POST, path, headers: headers) {
                try $0.content.encode([
                    "username": "demo-user", "email": "demo@example.com", "password": "password",
                    "password_confirmation": "password",
                ])
            }
            #expect(submitted.headers.first(name: .location) == path)
            let page = try await client.sendRequest(.GET, path, headers: headers)
            page.assertInertia { $0.component("Features/Forms/Precognition").flash("message", "Account created for demo-user!") }
        }
    }

    @Test func secondaryFormRedirectsWithItsOwnErrorBag() async throws {
        try await withDemo { app in
            let client = try app.testing()
            let headers = try await login(app)
            let path = "/features/forms/validation"
            let submitted = try await client.sendRequest(.POST, path + "/secondary", headers: headers) {
                try $0.content.encode(["title": "", "body": "short"])
            }
            #expect(submitted.status == .seeOther)
            #expect(submitted.headers.first(name: .location) == path)
            let page = try await client.sendRequest(.GET, path, headers: headers)
            page.assertInertia {
                $0.component("Features/Forms/Validation").errors([
                    "title": "The title field is required.", "body": "The body field must be at least 10 characters.",
                ], bag: "secondaryForm").missing("errors.title")
            }
        }
    }

    @Test func contactFeedReturnsTheNextTenContactsWithScrollMetadata() async throws {
        try await withDemo { app in
            let client = try app.testing()
            let headers = try await login(app)
            // Exercise the ID tie-breaker at a time SQLite's default Date decoder rounds up.
            let timestamp = Date(timeIntervalSince1970: 1_800_000_000.000_000_7)
            try await Contact.query(on: app.db).set(\.$createdAt, to: timestamp).update()
            let path = "/features/data-loading/infinite-scroll"
            let first = try AssertableInertia(await client.sendRequest(.GET, path, headers: headers))
            first.component("Features/DataLoading/InfiniteScroll").has("contacts.data", count: 10)
                .mergeProps(["contacts.data"])
            let firstID = try first.decode(Int.self, at: "props.contacts.data.9.id")
            let cursor = try first.decode(String.self, at: "scrollProps.contacts.nextPage")
            #expect(try first.decode(String.self, at: "props.contacts.next_cursor") == cursor)
            let next = try first.decode(String.self, at: "props.contacts.next_page_url")
            let second = try AssertableInertia(await client.sendRequest(.GET, next, headers: headers))
            second.has("contacts.data", count: 10)
            #expect(try second.decode(String.self, at: "scrollProps.contacts.currentPage") == cursor)
            let followingIDs = try (0..<10).map { try second.decode(Int.self, at: "props.contacts.data.\($0).id") }
            #expect(!followingIDs.contains(firstID))
        }
    }

    @Test func partialReloadMergeAndOnceVisitsExposeTheVuePageContracts() async throws {
        try await withDemo { app in
            let client = try app.testing()
            let headers = try await login(app)
            let base = "/features/data-loading/"
            var partial = headers
            partial.add(name: "X-Inertia-Partial-Component", value: "Features/DataLoading/PartialReloads")
            partial.add(name: "X-Inertia-Partial-Data", value: "stats")
            let stats = try await client.sendRequest(.GET, base + "partial-reloads", headers: partial)
            stats.assertInertia { $0.has("stats.total").has("stats.favorites").missing("timestamp").missing("users") }

            let merge = try await client.sendRequest(.GET, base + "prop-merging", headers: headers)
            merge.assertInertia {
                $0.component("Features/DataLoading/PropMerging").mergeProps(["contacts", "notifications"])
                    .prependProps(["activities"]).matchPropsOn(["contacts.id"]).where("contacts.0.name", "Alice")
            }
            let first = try await client.sendRequest(.GET, base + "once-props", headers: headers)
            try first.assertInertia { page in
                page.where("page", 1).has("staticData.randomId")
                let alias = try page.decode(String.self, at: "onceProps.shared-once-key.prop")
                let expiration = try page.decode(Int64.self, at: "onceProps.expiringData.expiresAt")
                #expect(alias == "aliasedData")
                #expect(expiration > 0)
            }
            var cached = headers
            cached.add(name: "X-Inertia-Except-Once-Props", value: "shared-once-key,staticData,freshData")
            let second = try await client.sendRequest(.GET, base + "once-props/2", headers: cached)
            second.assertInertia { $0.where("page", 2).missing("staticData").missing("aliasedData").has("freshData.value") }
        }
    }

    @Test func flashDataSurvivesOneVisitAndNavigationUsesProtocolResponses() async throws {
        try await withDemo { app in
            let client = try app.testing()
            let headers = try await login(app)
            let flash = "/features/state/flash-data"
            let warning = try await client.sendRequest(.POST, flash + "/warning", headers: headers)
            #expect(warning.headers.first(name: .location) == flash)
            let page = try await client.sendRequest(.GET, flash, headers: headers)
            page.assertInertia { $0.component("Features/State/FlashData").flash("type", "warning").flash("message", "Please check your input.") }
            let next = try await client.sendRequest(.GET, "/features/navigation/history-management?visit=2", headers: headers)
            next.assertInertia {
                $0.component("Features/Navigation/HistoryManagement").where("visit", 2).encryptHistory()
                #expect((try? $0.decode(String.self, at: "flash.message")) == nil)
            }
            let external = try await client.sendRequest(.POST, "/features/navigation/redirects/external", headers: headers)
            #expect(external.status == .conflict)
            #expect(external.headers.first(name: "X-Inertia-Location") == "https://cloud.laravel.com")
            let error = try await client.sendRequest(.GET, "/features/errors/http-exceptions/403", headers: headers)
            #expect(error.status == .forbidden)
            error.assertInertia { $0.component("ErrorPage").where("status", 403) }
            let unhandled = try await client.sendRequest(.GET, "/features/errors/http-exceptions/unhandled", headers: headers)
            #expect(unhandled.status.code == 418)
            #expect(unhandled.headers.first(name: "X-Inertia") == nil)
        }
    }
}

extension FeatureTests {
    @Test func preservedOrderIDRoundTripsAllDigitsThroughTheForm() async throws {
        try await withDemo { app in
            let client = try app.testing()
            let headers = try await login(app)
            let path = "/features/data-loading/big-integers"
            let expected = "900719925474099988"
            let page = try AssertableInertia(await client.sendRequest(.GET, path, headers: headers))
            page.where("orderId.$bigint", expected)
            #expect(try page.decode(Bool.self, at: "preserveBigIntegers"))
            var submission = headers
            submission.add(name: .referer, value: path + "?preserve=1")
            let submitted = try await client.sendRequest(.POST, path, headers: submission) {
                try $0.content.encode(["id": expected])
            }
            let destination = try #require(submitted.headers.first(name: .location))
            #expect(destination == path + "?preserve=1")
            let returned = try await client.sendRequest(.GET, destination, headers: headers)
            returned.assertInertia { $0.flash("receivedOrderId", expected) }
            let disabled = try await client.sendRequest(.GET, path + "?preserve=0", headers: headers)
            disabled.assertInertia { $0.where("preserve", false).where("orderId", Int64(900719925474099988)) }
        }
    }

    @Test func changingALiveVoteUpdatesTheTotalsAndTheVisitorsSelection() async throws {
        try await withDemo { app in
            let client = try app.testing()
            let headers = try await login(app)
            var http = headers
            http.remove(name: "X-Inertia")
            let path = "/features/data-loading/live-props"
            for framework in ["vue", "svelte"] {
                let response = try await client.sendRequest(.POST, path + "/votes", headers: http) {
                    try $0.content.encode(["framework": framework])
                }
                #expect(response.status == .noContent)
            }
            let page = try AssertableInertia(await client.sendRequest(.GET, path, headers: headers))
            page.component("Features/DataLoading/LiveProps").where("yourVote", "svelte")
                .where("votes", ["vue": 0, "react": 0, "svelte": 1])
            #expect(try page.decode(String.self, at: "liveProps.votes.listeners.0.channel.name") == "live-props")
            #expect(try page.decode(Int.self, at: "liveProps.slowTicks.throttle") == 3000)
        }
    }
}
