import Fluent
import Foundation
import Vapor

actor LiveHub {
    enum Channel: String, Codable, Sendable {
        case demo
        case liveProps = "live-props"
    }

    enum Event: String, Sendable {
        case vote = "VoteCast"
        case reaction = "ReactionAdded"
        case tick = "CounterTicked"
        case reset = "DemoDataReset"

        var name: String { "App\\Events\\" + rawValue }
    }

    struct Payload: Encodable, Sendable {
        struct Envelope: Encodable, Sendable {
            struct Props: Encodable, Sendable {
                var reactions: [String: Int]?
                var demoResetAt: String?
            }

            let event: String
            var props: Props?
        }

        let __inertia: Envelope
        var visitor: String?
        var framework: String?
        var reaction: String?
    }

    // Echo uses the public-channel subset of the Pusher protocol.
    private struct Command: Decodable {
        struct Subscription: Decodable { let channel: Channel? }
        let event: String
        let data: Subscription?
    }

    private struct Frame: Encodable {
        let event: String
        var channel: Channel?
        var data = "{}"
    }

    private struct Connection {
        let session: SessionID
        let socket: WebSocket
        var channels: Set<Channel> = []
    }

    private var connections: [String: Connection] = [:]
    private var resetMarker: DemoReset.Marker?
    private var reactionCounts: [String: Int] = [:]
    private var watcher: Task<Void, Never>?
    private var bursts: [UUID: Task<Void, Never>] = [:]
    private var stopping = false

    nonisolated func connect(_ socket: WebSocket, session: SessionID) {
        let (messages, continuation) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .bufferingNewest(32))
        socket.onText { _, message in continuation.yield(message) }
        socket.onClose.whenComplete { _ in continuation.finish() }
        Task { await receive(messages, from: socket, session: session) }
    }

    private func receive(_ messages: AsyncStream<String>, from socket: WebSocket, session: SessionID) async {
        guard !stopping else {
            socket.close(promise: nil)
            return
        }
        let id = "\(UInt32.random(in: 1 ... .max)).\(UInt32.random(in: 1 ... .max))"
        connections[id] = Connection(session: session, socket: socket)
        send(.init(event: "pusher:connection_established", data: #"{"socket_id":"\#(id)","activity_timeout":120}"#), to: socket)
        defer { connections.removeValue(forKey: id) }

        for await message in messages {
            guard connections[id] != nil else { return }
            guard let command = try? JSONDecoder().decode(Command.self, from: Data(message.utf8)) else { continue }
            switch command.event {
            case "pusher:subscribe":
                guard let channel = command.data?.channel else { continue }
                connections[id]?.channels.insert(channel)
                send(.init(event: "pusher_internal:subscription_succeeded", channel: channel), to: socket)
            case "pusher:unsubscribe":
                if let channel = command.data?.channel { connections[id]?.channels.remove(channel) }
            case "pusher:ping":
                send(.init(event: "pusher:pong"), to: socket)
            default:
                continue
            }
        }
    }

    func disconnect(session: SessionID) {
        for id in connections.keys.filter({ connections[$0]?.session == session }) {
            connections.removeValue(forKey: id)?.socket.close(code: .policyViolation, promise: nil)
        }
    }

    func vote(visitor: String, framework: String, excluding socketID: String?, session: SessionID) {
        let excluded = socketID.flatMap { connections[$0]?.session == session ? $0 : nil }
        publish(.vote, on: .liveProps, payload: .init(
            __inertia: .init(event: Event.vote.name), visitor: visitor, framework: framework
        ), excluding: excluded)
    }

    func reaction(visitor: String, reaction: String, counts: [String: Int], marker: DemoReset.Marker) {
        observeReset(marker)
        guard marker.id == resetMarker?.id else { return }
        if counts.values.reduce(0, +) >= reactionCounts.values.reduce(0, +) {
            reactionCounts = counts
        }
        publish(.reaction, on: .liveProps, payload: .init(
            __inertia: .init(event: Event.reaction.name, props: .init(reactions: reactionCounts)),
            visitor: visitor, reaction: reaction
        ))
    }

    func watch(on database: any Database, logger: Logger) async throws {
        observeReset(try await DemoReset.marker(on: database))
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(500))
                    let marker = try await DemoReset.marker(on: database)
                    await self?.observeReset(marker)
                } catch is CancellationError {
                    return
                } catch {
                    logger.report(error: error)
                }
            }
        }
    }

    private func observeReset(_ marker: DemoReset.Marker) {
        guard let previous = resetMarker else {
            resetMarker = marker
            return
        }
        guard marker.id > previous.id else { return }
        resetMarker = marker
        reactionCounts = [:]
        publish(.reset, on: .demo, payload: .init(
            __inertia: .init(event: Event.reset.name, props: .init(demoResetAt: marker.timestamp))
        ))
    }

    func burst(on database: any Database, marker: DemoReset.Marker, logger: Logger) {
        guard !stopping else { return }
        let id = UUID()
        bursts[id] = Task {
            defer { self.bursts.removeValue(forKey: id) }
            do {
                for tick in 0..<20 {
                    if tick > 0 { try await Task.sleep(for: .milliseconds(200)) }
                    try Task.checkCancellation()
                    guard try await LiveData.tick(on: database, marker: marker) else { return }
                    self.publish(.tick, on: .liveProps, payload: .init(__inertia: .init(event: Event.tick.name)))
                }
            } catch is CancellationError {
                return
            } catch {
                logger.report(error: error)
            }
        }
    }

    func shutdown() async {
        stopping = true
        for connection in connections.values { connection.socket.close(promise: nil) }
        connections.removeAll()
        let tasks = Array(bursts.values) + [watcher].compactMap { $0 }
        tasks.forEach { $0.cancel() }
        for task in tasks { await task.value }
    }

    private func publish(_ event: Event, on channel: Channel, payload: Payload, excluding excluded: String? = nil) {
        guard let payloadData = try? JSONEncoder().encode(payload) else { return }
        let frame = Frame(event: event.name, channel: channel, data: String(decoding: payloadData, as: UTF8.self))
        guard let data = try? JSONEncoder().encode(frame) else { return }
        let text = String(decoding: data, as: UTF8.self)
        for (id, connection) in connections where id != excluded && connection.channels.contains(channel) {
            connection.socket.send(text)
        }
    }

    private func send(_ frame: Frame, to socket: WebSocket) {
        if let data = try? JSONEncoder().encode(frame) {
            socket.send(String(decoding: data, as: UTF8.self))
        }
    }
}

struct LiveLifecycle: LifecycleHandler {
    let hub: LiveHub

    func didBootAsync(_ app: Application) async throws {
        try await hub.watch(on: app.db, logger: app.logger)
    }

    func shutdownAsync(_ app: Application) async {
        await hub.shutdown()
    }
}
