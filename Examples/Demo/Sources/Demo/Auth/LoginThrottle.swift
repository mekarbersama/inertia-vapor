actor LoginThrottle {
    private struct Attempts {
        let expiration: ContinuousClock.Instant
        var count: Int
    }

    private let clock = ContinuousClock()
    let limit: Int

    init(limit: Int = 5) { self.limit = limit }
    private var attempts: [String: Attempts] = [:]

    func record(_ key: String) -> Int? {
        let now = clock.now
        attempts = attempts.filter { $0.value.expiration > now }
        var entry = attempts[key] ?? Attempts(expiration: now.advanced(by: .seconds(60)), count: 0)
        guard entry.count < limit else {
            return Int(now.duration(to: entry.expiration).components.seconds) + 1
        }
        entry.count += 1
        attempts[key] = entry
        return nil
    }

    func clear(_ key: String) {
        attempts.removeValue(forKey: key)
    }
}
