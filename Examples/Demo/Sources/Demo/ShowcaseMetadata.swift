import Inertia
import Vapor

/// These two official showcase pages use optional client features beyond the adapter's standard prop types.
enum ShowcaseMetadata {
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

    static func configure(_ page: inout InertiaPage, on request: Request) {
        guard request.auth.has(DemoUser.self) else { return }
        var liveProps: [String: LiveProp] = ["demoResetAt": LiveProp(.demo, .reset)]
        if page.component == "Features/DataLoading/LiveProps" {
            liveProps["votes"] = .init(.liveProps, .vote)
            liveProps["yourVote"] = .init(.liveProps, .vote)
            liveProps["reactions"] = .init(.liveProps, .reaction)
            liveProps["ticks"] = .init(.liveProps, .tick)
            liveProps["slowTicks"] = .init(.liveProps, .tick, throttle: 3000)
        }
        page.liveProps = liveProps
        page.preserveBigIntegers = page.component == "Features/DataLoading/BigIntegers"
            && !["0", "false", "off", "no"].contains(request.query[String.self, at: "preserve"]?.lowercased() ?? "")
    }
}
