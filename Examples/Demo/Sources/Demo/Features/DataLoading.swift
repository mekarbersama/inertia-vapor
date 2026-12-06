import Fluent
import Foundation
import Inertia
import Vapor

struct DataLoading: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let data = routes.grouped("features", "data-loading")
        data.get("deferred-props", use: deferredProps)
        data.get("partial-reloads", use: partialReloads)
        data.get("infinite-scroll", use: infiniteScroll)
        data.get("when-visible", use: whenVisible)
        data.get("polling", use: polling)
        data.get("prop-merging", use: propMerging)
        data.get("once-props", use: onceProps)
        data.get("once-props", ":page", use: onceProps)
        data.get("optional-props", use: optionalProps)
        data.get("big-integers", use: bigIntegers)
        data.post("big-integers", use: submitBigInteger)
    }

    private struct LabelledContact: Encodable, Sendable {
        let id: Int
        let name: String

        init(_ contact: Contact) throws {
            id = try contact.requireID()
            name = "\(contact.firstName) \(contact.lastName)"
        }
    }

    private struct ContactStats: Encodable, Sendable {
        let totalContacts: Int
        let totalFavorites: Int
    }

    private struct GeneratedStats: Encodable, Sendable {
        let totalContacts: Int
        let generated: String
    }

    private struct TimestampStats: Encodable, Sendable {
        let totalContacts: Int
        let generatedAt: String
    }

    private struct GeneratedContacts: Encodable, Sendable {
        let contacts: [LabelledContact]
        let generatedAt: String
    }

    private struct User: Encodable, Sendable {
        let id: Int
        let name: String
        let role: String
    }

    private struct MergeEntry: Encodable, Sendable {
        let id: Int
        let name: String
        let updated: String
    }

    private struct Notification: Encodable, Sendable {
        let id: Int
        let message: String
        let type: String
    }

    private struct Activity: Encodable, Sendable {
        let id: Int
        let action: String
        let subject: String
        let time: String
    }

    private struct OnceValue: Encodable, Sendable {
        let generatedAt: String
        let randomId: Int?
        let value: Int?

        init(randomID: Bool) {
            generatedAt = DemoVisit.timestamp()
            randomId = randomID ? Int.random(in: 1000...9999) : nil
            value = randomID ? nil : Int.random(in: 1...1000)
        }
    }

    private struct DynamicData: Encodable, Sendable {
        let timestamp: String
        let randomNumber: Int
    }

    private enum FlakyReport: Error { case unavailable }

    private func deferredProps(_ request: Request) async throws -> InertiaResponse {
        request.inertia.render("Features/DataLoading/DeferredProps", props: [
            "quickStat": .value("Loaded instantly"),
            "slowStats": .defer { request in
                try await Task.sleep(for: .milliseconds(800))
                let total = try await Contact.query(on: request.db).count()
                let favorites = try await Contact.query(on: request.db).filter(\.$isFavorite == true).count()
                return ContactStats(totalContacts: total, totalFavorites: favorites)
            },
            "heavyData": .defer { request in
                try await Task.sleep(for: .milliseconds(1500))
                return try await Contact.query(on: request.db).sort(\.$createdAt, .descending)
                    .sort(\.$id, .descending).limit(5).all().map(LabelledContact.init)
            }.group("heavy"),
            "flakyReport": .defer { request in
                try await Task.sleep(for: .milliseconds(600))
                guard request.headers.first(name: "X-Force-Success") != nil else { throw FlakyReport.unavailable }
                return ["value": Int.random(in: 1000...9999)]
            }.rescue(),
        ])
    }

    private func partialReloads(_ request: Request) async throws -> InertiaResponse {
        request.inertia.render("Features/DataLoading/PartialReloads", props: [
            "users": .value([
                User(id: 1, name: "Alice", role: "Admin"),
                User(id: 2, name: "Bob", role: "Editor"),
                User(id: 3, name: "Charlie", role: "Viewer"),
            ]),
            "stats": .lazy { request in
                let total = try await Contact.query(on: request.db).count()
                let favorites = try await Contact.query(on: request.db).filter(\.$isFavorite == true).count()
                return ["total": total, "favorites": favorites]
            },
            "timestamp": .lazy { _ in DemoVisit.timestamp() },
            "randomNumber": .lazy { _ in Int.random(in: 1...1000) },
        ])
    }

    private func infiniteScroll(_ request: Request) async throws -> InertiaResponse {
        request.inertia.render("Features/DataLoading/InfiniteScroll", props: [
            "contacts": .scroll { request in
                let query = Contact.query(on: request.db)
                let filter = request.query[String.self, at: "favorites"]?.lowercased() ?? ""
                if ["1", "true", "yes", "on"].contains(filter) { query.filter(\.$isFavorite == true) }
                return try await ContactPages.load(query, on: request, order: .latest, pageSize: 10)
            },
        ])
    }

    private func whenVisible(_ request: Request) async throws -> InertiaResponse {
        request.inertia.render("Features/DataLoading/WhenVisible", props: [
            "section1": .optional { request in
                try await Task.sleep(for: .milliseconds(500))
                return try await Self.contacts(on: request.db)
            },
            "section2": .optional { request in
                try await Task.sleep(for: .milliseconds(800))
                return try await GeneratedStats(totalContacts: Contact.query(on: request.db).count(), generated: DemoVisit.timestamp())
            },
            "section3": .optional { request in
                try await Task.sleep(for: .milliseconds(600))
                return try await Contact.query(on: request.db).filter(\.$isFavorite == true)
                    .sort(\.$id).limit(5).all().map(LabelledContact.init)
            },
        ])
    }

    private func polling(_ request: Request) async throws -> InertiaResponse {
        request.inertia.render("Features/DataLoading/Polling", props: [
            "currentTime": .lazy { _ in DemoVisit.timestamp() },
            "randomNumber": .lazy { _ in
                try await Task.sleep(for: .milliseconds(Int.random(in: 500...3000)))
                return Int.random(in: 1...1000)
            },
            "contactCount": .lazy { try await Contact.query(on: $0.db).count() },
        ])
    }

    private func propMerging(_ request: Request) async throws -> InertiaResponse {
        let reset = request.headers.first(name: "X-Inertia-Reset")?.split(separator: ",").contains("contacts") == true
        let partial = request.headers.first(name: "X-Inertia-Partial-Data") != nil
        let sessionKey = "demo.propMergingCount"
        let previous = request.session.data[sessionKey].flatMap(Int.init) ?? 1
        let count = reset || !partial ? 1 : min(previous + 1, 5)
        request.session.data[sessionKey] = String(count)

        let timestamp = DemoVisit.timestamp()
        let time = String(timestamp.suffix(8))
        let names = ["Alice", "Bob", "Charlie", "Diana", "Eve"]
        let contacts = names.prefix(count).enumerated().map { index, name in
            MergeEntry(id: index + 1, name: name, updated: time)
        }
        return request.inertia.render("Features/DataLoading/PropMerging", props: [
            "notifications": .merge([Notification(
                id: Int.random(in: 1000...9999), message: "Notification at \(time)",
                type: ["info", "success", "warning", "error", "alert", "update", "reminder", "system", "promo", "social"]
                    .randomElement() ?? "info"
            )]),
            "activities": .merge([Activity(
                id: Int.random(in: 1000...9999),
                action: ["created", "updated", "deleted", "restored", "archived", "published"].randomElement() ?? "created",
                subject: ["Contact", "Organization", "Note", "Invoice", "Report", "Task"].randomElement() ?? "Contact",
                time: time
            )]).prepend(),
            "contacts": .merge(contacts).matchOn("id"),
            "timestamp": .value(timestamp),
        ])
    }

    private func optionalProps(_ request: Request) async throws -> InertiaResponse {
        request.inertia.render("Features/DataLoading/OptionalProps", props: [
            "regularData": .value([
                "timestamp": DemoVisit.timestamp(),
                "message": "This prop is always included in the response.",
            ]),
            "optionalData": .optional { request in
                try await Task.sleep(for: .milliseconds(500))
                return try await GeneratedContacts(contacts: Self.contacts(on: request.db), generatedAt: DemoVisit.timestamp())
            },
            "deferredData": .defer { request in
                try await Task.sleep(for: .milliseconds(600))
                return try await TimestampStats(totalContacts: Contact.query(on: request.db).count(), generatedAt: DemoVisit.timestamp())
            },
        ])
    }

    private func onceProps(_ request: Request) async throws -> InertiaResponse {
        let page = request.parameters.get("page") ?? "1"
        guard page == "1" || page == "2" else { throw Abort(.notFound) }
        return request.inertia.render("Features/DataLoading/OnceProps", props: [
            "page": .value(Int(page) ?? 1),
            "staticData": .once { OnceValue(randomID: true) },
            "freshData": .once { OnceValue(randomID: false) }.fresh(),
            "expiringData": .once { OnceValue(randomID: false) }.until(.now.addingTimeInterval(5)),
            "aliasedData": .once { OnceValue(randomID: false) }.as("shared-once-key"),
            "dynamicData": .value(DynamicData(timestamp: DemoVisit.timestamp(), randomNumber: Int.random(in: 1...1000))),
        ])
    }

    private func bigIntegers(_ request: Request) async throws -> InertiaResponse {
        let preserve = !["0", "false", "off", "no"].contains(request.query[String.self, at: "preserve"]?.lowercased() ?? "")
        let orderID: Int64 = 900_719_925_474_099_988
        let orderProp: any InertiaProp = preserve ? .value(["$bigint": String(orderID)]) : .value(orderID)
        return request.inertia.render("Features/DataLoading/BigIntegers", props: [
            "preserve": .value(preserve),
            "orderId": orderProp,
            "expectedOrderId": .value(String(orderID)),
            "customerId": .value(42),
        ])
    }

    private func submitBigInteger(_ request: Request) async throws -> Response {
        struct Input: Decodable {
            let id: Int64?

            init(from decoder: any Decoder) throws {
                let data = try decoder.container(keyedBy: CodingKeys.self)
                id = (try? data.decode(Int64.self, forKey: .id))
                    ?? (try? data.decode(String.self, forKey: .id)).flatMap(Int64.init)
            }

            enum CodingKeys: String, CodingKey { case id }
        }

        let input = try request.content.decode(Input.self)
        if let id = input.id {
            try request.inertia.flash("receivedOrderId", String(id))
        } else {
            try request.inertia.withErrors(["id": "The id field must be an integer."])
        }
        return request.inertia.redirectBack(fallback: "/features/data-loading/big-integers")
    }

    private static func contacts(on database: any Database) async throws -> [LabelledContact] {
        try await Contact.query(on: database).sort(\.$id).limit(3).all().map(LabelledContact.init)
    }
}
