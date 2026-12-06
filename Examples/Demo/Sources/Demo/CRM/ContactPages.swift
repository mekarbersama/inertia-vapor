import Fluent
import Foundation
import Inertia
import Vapor

struct ContactPages {
    enum Order: Sendable { case name, latest }
    private struct Cursor: Codable {
        let first_name: String
        let last_name: String
        let id: Int
        let created_at: Date?
        let _pointsToNextItems: Bool

        init(_ contact: Contact, forward: Bool, order: Order) throws {
            first_name = contact.firstName
            last_name = contact.lastName
            id = try contact.requireID()
            created_at = order == .latest ? contact.createdAt : nil
            _pointsToNextItems = forward
        }

        init?(encoded: String) {
            var base64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
            guard let data = Data(base64Encoded: base64),
                  let cursor = try? JSONDecoder().decode(Self.self, from: data)
            else { return nil }
            self = cursor
        }

        func encoded() throws -> String {
            try JSONEncoder().encode(self).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
    }

    struct DataPage: Scrollable {
        let scrollMetadata: ScrollPageMetadata
        let data: [Contact.Summary]
        let next_cursor: String?
        let next_page_url: String?
        let prev_cursor: String?
        let prev_page_url: String?

        private enum CodingKeys: String, CodingKey {
            case data, next_cursor, next_page_url, prev_cursor, prev_page_url
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(data, forKey: .data)
            try container.encode(next_cursor, forKey: .next_cursor)
            try container.encode(next_page_url, forKey: .next_page_url)
            try container.encode(prev_cursor, forKey: .prev_cursor)
            try container.encode(prev_page_url, forKey: .prev_page_url)
        }
    }

    static func load(
        _ query: QueryBuilder<Contact>,
        on request: Request,
        order: Order = .name,
        pageSize: Int = 15
    ) async throws -> DataPage {
        let token = request.query[String.self, at: "cursor"]
        let cursor = token.flatMap(Cursor.init(encoded:)).flatMap { candidate in
            (candidate.created_at != nil) == (order == .latest) ? candidate : nil
        }
        let forward = cursor?._pointsToNextItems ?? true
        let ascending = order == .name ? forward : !forward
        let comparison: DatabaseQuery.Filter.Method = ascending ? .greaterThan : .lessThan

        if let cursor {
            // Earlier cursors rounded creation times to microseconds. Prefer the stored
            // timestamp when the boundary row still exists.
            let boundaryTime: Date?
            if let time = cursor.created_at {
                let boundary = try await Contact.query(on: request.db)
                    .filter(\.$id == cursor.id).field(\.$createdAt).first()
                boundaryTime = boundary?.createdAt ?? time
            } else {
                boundaryTime = nil
            }
            query.group(.or) { alternatives in
                if let time = boundaryTime {
                    alternatives.filter(\.$createdAt, comparison, time)
                    alternatives.group(.and) {
                        $0.filter(\.$createdAt == time)
                            .filter(\.$id, comparison, cursor.id)
                    }
                } else {
                    alternatives.filter(\.$firstName, comparison, cursor.first_name)
                    alternatives.group(.and) {
                        $0.filter(\.$firstName == cursor.first_name)
                            .filter(\.$lastName, comparison, cursor.last_name)
                    }
                    alternatives.group(.and) {
                        $0.filter(\.$firstName == cursor.first_name)
                            .filter(\.$lastName == cursor.last_name)
                            .filter(\.$id, comparison, cursor.id)
                    }
                }
            }
        }

        let direction: DatabaseQuery.Sort.Direction = ascending ? .ascending : .descending
        switch order {
        case .name:
            query.sort(\.$firstName, direction).sort(\.$lastName, direction)
        case .latest:
            query.sort(\.$createdAt, direction)
        }
        let fetched = try await query.with(\.$organization).sort(\.$id, direction).limit(pageSize + 1).all()
        var contacts = Array(fetched.prefix(pageSize))
        if !forward { contacts.reverse() }

        let more = fetched.count > pageSize
        let hasPrevious = forward ? cursor != nil : more
        let hasNext = forward ? more : cursor != nil
        let previous = try (hasPrevious ? contacts.first : nil).map { try Cursor($0, forward: false, order: order).encoded() }
        let next = try (hasNext ? contacts.last : nil).map { try Cursor($0, forward: true, order: order).encoded() }
        return try DataPage(
            scrollMetadata: .init(
                pageName: "cursor",
                previousPage: previous.map(ScrollPageToken.cursor),
                nextPage: next.map(ScrollPageToken.cursor),
                currentPage: cursor == nil ? .number(1) : token.map(ScrollPageToken.cursor)
            ),
            data: contacts.map { try $0.summary() },
            next_cursor: next,
            next_page_url: next.map { pageURL(on: request, name: "cursor", value: $0) },
            prev_cursor: previous,
            prev_page_url: previous.map { pageURL(on: request, name: "cursor", value: $0) }
        )
    }

    static func pageURL(on request: Request, name: String, value: String) -> String {
        var url = URLComponents(string: request.url.path + (request.url.query.map { "?" + $0 } ?? "")) ?? URLComponents()
        url.queryItems = (url.queryItems ?? []).filter { $0.name != name } + [URLQueryItem(name: name, value: value)]
        return url.string ?? request.url.path
    }
}
