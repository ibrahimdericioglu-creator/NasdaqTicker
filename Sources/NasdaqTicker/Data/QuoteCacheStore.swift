import Foundation

public struct CachedQuoteEntry: Codable, Sendable {
    public let symbol: String
    public let price: Double?
    public let previousClose: Double?
    public let change: Double?
    public let percentChange: Double?
    public let updatedAt: Date?
    public let isWebSocket: Bool

    public init(from quote: StockQuote) {
        self.symbol = quote.symbol
        self.price = quote.price
        self.previousClose = quote.previousClose
        self.change = quote.change
        self.percentChange = quote.percentChange
        self.updatedAt = quote.updatedAt
        self.isWebSocket = quote.isWebSocket
    }

    public func toStockQuote() -> StockQuote {
        StockQuote(
            symbol: symbol,
            price: price,
            previousClose: previousClose,
            change: change,
            percentChange: percentChange,
            updatedAt: updatedAt,
            isWebSocket: isWebSocket,
            lastFlashDirection: nil,
            lastFlashDate: nil
        )
    }
}

public struct CachedQuoteDiskPayload: Codable, Sendable {
    public var nyDate: String
    public var previousCloses: [String: Double]
    public var lastQuotes: [String: CachedQuoteEntry]

    public init(
        nyDate: String,
        previousCloses: [String: Double] = [:],
        lastQuotes: [String: CachedQuoteEntry] = [:]
    ) {
        self.nyDate = nyDate
        self.previousCloses = previousCloses
        self.lastQuotes = lastQuotes
    }
}

public final class QuoteCacheStore: @unchecked Sendable {
    public let fileURL: URL

    private let fileManager: FileManager
    private let queue = DispatchQueue(label: "com.local.nasdaqticker.quotecache")
    private var pendingWorkItem: DispatchWorkItem?

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = appSupport.appendingPathComponent("NasdaqTicker", isDirectory: true)
        self.fileURL = dir.appendingPathComponent("quote_cache.json", isDirectory: false)
    }

    public func load(currentNYDate: String) -> CachedQuoteDiskPayload {
        queue.sync {
            guard let data = try? Data(contentsOf: fileURL),
                  var payload = try? JSONDecoder().decode(CachedQuoteDiskPayload.self, from: data) else {
                return CachedQuoteDiskPayload(nyDate: currentNYDate)
            }

            if payload.nyDate != currentNYDate {
                // Previous closes belong to a previous NY day; discard stale pc while keeping last prices visible
                payload.previousCloses = [:]
                payload.nyDate = currentNYDate
            }

            return payload
        }
    }

    public func scheduleSave(_ payload: CachedQuoteDiskPayload, delaySeconds: TimeInterval = 10.0) {
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                self?.writePayload(payload)
            }
            self.pendingWorkItem = workItem
            self.queue.asyncAfter(deadline: .now() + delaySeconds, execute: workItem)
        }
    }

    public func flushNow(_ payload: CachedQuoteDiskPayload) {
        queue.sync {
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
            writePayload(payload)
        }
    }

    private func writePayload(_ payload: CachedQuoteDiskPayload) {
        let dir = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let encoder = JSONEncoder()
        if let data = try? encoder.encode(payload) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}
