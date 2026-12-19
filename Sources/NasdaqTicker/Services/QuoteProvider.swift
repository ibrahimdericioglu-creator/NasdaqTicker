import Foundation

public protocol QuoteProvider: Sendable {
    func start(
        apiKey: String,
        symbols: [String],
        cachedPreviousCloses: [String: Double],
        cachedNYDate: String
    ) -> AsyncStream<ProviderEvent>

    func stop() async
    func updateSymbols(_ symbols: [String]) async
    func handleSystemWake() async
    func setNetworkAvailable(_ available: Bool) async
    func validateAPIKey(_ apiKey: String) async -> Result<Void, ProviderError>
}

public actor TradeBuffer {
    public struct BufferedTrade: Sendable {
        public let price: Double
        public let timestampMs: Int64
    }

    private var pending: [String: BufferedTrade] = [:]

    public init() {}

    public func record(symbol: String, price: Double, timestampMs: Int64) {
        guard price > 0 else { return }
        if let existing = pending[symbol], timestampMs < existing.timestampMs {
            return
        }
        pending[symbol] = BufferedTrade(price: price, timestampMs: timestampMs)
    }

    public func drain() -> [String: BufferedTrade] {
        guard !pending.isEmpty else { return [:] }
        let snapshot = pending
        pending.removeAll(keepingCapacity: true)
        return snapshot
    }

    public func clear() {
        pending.removeAll()
    }
}
