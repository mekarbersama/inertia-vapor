import Vapor

enum EncryptHistoryKey: StorageKey { typealias Value = Bool }
enum ClearHistoryKey: StorageKey { typealias Value = Bool }

extension InertiaRequest {
    public func encryptHistory(_ enabled: Bool = true) {
        request.storage[EncryptHistoryKey.self] = enabled
    }

    public func clearHistory() {
        request.storage[ClearHistoryKey.self] = true
    }
}

extension InertiaResponse {
    public func encryptHistory(_ enabled: Bool = true) -> Self {
        var response = self
        response.historyEncryption = enabled
        return response
    }

    public func clearHistory() -> Self {
        var response = self
        response.clearsHistory = true
        return response
    }
}
