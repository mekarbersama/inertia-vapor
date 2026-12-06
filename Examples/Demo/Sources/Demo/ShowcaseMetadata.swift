import Foundation
import Vapor

/// These two official showcase pages use optional client features beyond the adapter's standard prop types.
struct ShowcaseMetadata: AsyncMiddleware {
    private struct LiveProp: Encodable {
        struct Listener: Encodable {
            struct Channel: Encodable {
                let name: String
                let type = "public"
            }
            let channel: Channel
            let events: [String]
        }
        let listeners: [Listener]
        let throttle: Int?

        init(_ channel: LiveHub.Channel, _ event: LiveHub.Event, throttle: Int? = nil) {
            listeners = [.init(channel: .init(name: channel.rawValue), events: [event.name])]
            self.throttle = throttle
        }
    }

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let response = try await next.respond(to: request)
        guard request.auth.has(DemoUser.self), let text = response.body.string else { return response }
        let start: String.Index
        if response.headers.first(name: "X-Inertia") == "true", text.first == "{" {
            start = text.index(after: text.startIndex)
        } else if response.headers.contentType == .html,
                  let marker = text.range(of: #"<script data-page="app" type="application/json">{"#) {
            start = marker.upperBound
        } else {
            return response
        }
        var liveProps: [String: LiveProp] = ["demoResetAt": LiveProp(.demo, .reset)]
        if request.url.path == "/features/data-loading/live-props" && response.status == .ok {
            liveProps["votes"] = .init(.liveProps, .vote)
            liveProps["yourVote"] = .init(.liveProps, .vote)
            liveProps["reactions"] = .init(.liveProps, .reaction)
            liveProps["ticks"] = .init(.liveProps, .tick)
            liveProps["slowTicks"] = .init(.liveProps, .tick, throttle: 3000)
        }
        let listeners = String(decoding: try JSONEncoder().encode(liveProps), as: UTF8.self)
        var fields = #""liveProps":\#(listeners),"#
        if request.url.path == "/features/data-loading/big-integers",
           !["0", "false", "off", "no"].contains(request.query[String.self, at: "preserve"]?.lowercased() ?? "") {
            fields += #""preserveBigIntegers":true,"#
        }
        // Add the fields without re-encoding user props, which may contain 64-bit integers.
        response.body = .init(string: text[..<start] + fields + text[start...])
        return response
    }
}
