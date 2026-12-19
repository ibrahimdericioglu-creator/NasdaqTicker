import AppKit
import Combine
import Foundation

@MainActor
public final class TickerViewModel: ObservableObject {
    @Published public private(set) var constituents: [StockConstituent] = []
    @Published public private(set) var quotesBySymbol: [String: StockQuote] = [:]
    @Published public private(set) var displayedQuotes: [StockQuote] = []
    @Published public private(set) var connectionStatus: ConnectionStatus = .connecting
    @Published public private(set) var marketStatus: MarketSessionState = .closed(reason: nil)
    @Published public private(set) var bannerError: String? = nil
    @Published public private(set) var hasAPIKey: Bool = false
    @Published public private(set) var wsSymbolCount: Int = 0
    @Published public private(set) var restSymbolCount: Int = 0
    @Published public private(set) var lastUpdatedAt: Date? = nil

    public var onRequireAPIKeySettings: (() -> Void)?

    public let settings: AppSettings
    private let symbolStore: SymbolStore
    private let cacheStore: QuoteCacheStore
    private let keychainStore: KeychainStore
    private let provider: QuoteProvider
    private let networkMonitor: NetworkMonitor

    private var previousClosesCache: [String: Double] = [:]
    private var cacheNYDate: String = MarketHoursHelper.nyDateString()
    private var streamTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var wakeObserver: NSObjectProtocol?
    private var didStart = false

    public var symbolsFileURL: URL {
        symbolStore.fileURL
    }

    public init(
        settings: AppSettings,
        symbolStore: SymbolStore = SymbolStore(),
        cacheStore: QuoteCacheStore = QuoteCacheStore(),
        keychainStore: KeychainStore = KeychainStore(),
        provider: QuoteProvider = FinnhubProvider(),
        networkMonitor: NetworkMonitor = NetworkMonitor()
    ) {
        self.settings = settings
        self.symbolStore = symbolStore
        self.cacheStore = cacheStore
        self.keychainStore = keychainStore
        self.provider = provider
        self.networkMonitor = networkMonitor

        bindSettings()
    }

    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    public func start() {
        guard !didStart else { return }
        didStart = true

        constituents = symbolStore.load()

        let todayNY = MarketHoursHelper.nyDateString()
        let diskCache = cacheStore.load(currentNYDate: todayNY)
        self.cacheNYDate = diskCache.nyDate
        self.previousClosesCache = diskCache.previousCloses

        for (sym, entry) in diskCache.lastQuotes {
            quotesBySymbol[sym] = entry.toStockQuote()
        }

        ensurePlaceholdersForActiveSymbols()
        rebuildDisplayedQuotes()

        let initialOpen = MarketHoursHelper.isRegularMarketHours()
        marketStatus = initialOpen ? .open : .closed(reason: nil)

        networkMonitor.start { [weak self] connected in
            Task { @MainActor [weak self] in
                await self?.handleNetworkChange(connected)
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.provider.handleSystemWake()
            }
        }

        if let existingKey = keychainStore.loadAPIKey() {
            hasAPIKey = true
            startStreaming(apiKey: existingKey)
        } else {
            hasAPIKey = false
            connectionStatus = .missingAPIKey
            bannerError = "Finnhub API anahtarı gerekli — Ayarlar'dan ekleyin"
            onRequireAPIKeySettings?()
        }
    }

    public func prepareForTermination() {
        streamTask?.cancel()
        streamTask = nil
        networkMonitor.stop()
        let provider = self.provider
        Task.detached {
            await provider.stop()
        }
        cacheStore.flushNow(makeDiskPayload())
    }

    public func flushCacheAndStop() async {
        streamTask?.cancel()
        streamTask = nil
        networkMonitor.stop()
        await provider.stop()
        cacheStore.flushNow(makeDiskPayload())
    }

    // MARK: - Active Symbols & Sorting

    public var orderedActiveSymbols: [String] {
        var result: [String] = []
        var seen = Set<String>()

        if settings.showQQQ {
            result.append(DefaultNasdaq100.qqq.symbol)
            seen.insert(DefaultNasdaq100.qqq.symbol)
        }

        let sortedByWeight = constituents.sorted { lhs, rhs in
            if lhs.weight != rhs.weight {
                return lhs.weight > rhs.weight
            }
            return lhs.symbol < rhs.symbol
        }

        for item in sortedByWeight {
            if !seen.contains(item.symbol) {
                seen.insert(item.symbol)
                result.append(item.symbol)
            }
        }

        return result
    }

    public func isWebSocketSymbol(_ symbol: String) -> Bool {
        let active = orderedActiveSymbols
        let wsPrefix = Set(active.prefix(FinnhubProvider.maxWebSocketSymbols))
        return wsPrefix.contains(symbol.uppercased())
    }

    // MARK: - API Key Management

    public func currentSavedAPIKey() -> String? {
        keychainStore.loadAPIKey()
    }

    public func saveAPIKey(_ rawKey: String) throws {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ProviderError.invalidAPIKey
        }
        try keychainStore.saveAPIKey(trimmed)
        hasAPIKey = true
        bannerError = nil
        startStreaming(apiKey: trimmed)
    }

    public func deleteAPIKey() throws {
        try keychainStore.deleteAPIKey()
        hasAPIKey = false
        streamTask?.cancel()
        streamTask = nil
        Task {
            await provider.stop()
        }
        connectionStatus = .missingAPIKey
        bannerError = "Finnhub API anahtarı gerekli — Ayarlar'dan ekleyin"
    }

    public func testAPIKey(_ candidateKey: String) async -> Result<Void, ProviderError> {
        let keyToTest: String
        let trimmed = candidateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            keyToTest = trimmed
        } else if let stored = keychainStore.loadAPIKey() {
            keyToTest = stored
        } else {
            return .failure(.invalidAPIKey)
        }
        return await provider.validateAPIKey(keyToTest)
    }

    // MARK: - Constituent List Management

    @discardableResult
    public func addSymbol(_ rawSymbol: String, name: String? = nil, weight: Double = 0.01) -> Bool {
        let clean = rawSymbol.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              clean.range(of: "^[A-Z0-9.\\-]{1,10}$", options: .regularExpression) != nil else {
            return false
        }
        guard !constituents.contains(where: { $0.symbol == clean }) else {
            return false
        }

        let displayName = (name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? clean
        constituents.append(StockConstituent(symbol: clean, name: displayName, weight: weight))
        symbolStore.save(constituents)
        applySymbolChanges()
        return true
    }

    public func removeSymbol(_ symbol: String) {
        let target = symbol.uppercased()
        constituents.removeAll { $0.symbol == target }
        symbolStore.save(constituents)
        applySymbolChanges()
    }

    public func reloadSymbolsFromDisk() {
        constituents = symbolStore.load()
        applySymbolChanges()
    }

    public func resetSymbolsToDefault() {
        constituents = symbolStore.resetToDefault()
        applySymbolChanges()
    }

    // MARK: - Private

    private func bindSettings() {
        settings.$sortOrder
            .dropFirst()
            .sink { [weak self] _ in
                self?.rebuildDisplayedQuotes()
            }
            .store(in: &cancellables)

        settings.$showQQQ
            .dropFirst()
            .sink { [weak self] _ in
                self?.applySymbolChanges()
            }
            .store(in: &cancellables)
    }

    private func applySymbolChanges() {
        ensurePlaceholdersForActiveSymbols()
        rebuildDisplayedQuotes()
        let symbols = orderedActiveSymbols
        Task { [provider = self.provider] in
            await provider.updateSymbols(symbols)
        }
    }

    private func startStreaming(apiKey: String) {
        streamTask?.cancel()

        let activeSymbols = orderedActiveSymbols
        let pcSnapshot = previousClosesCache
        let nyDate = cacheNYDate
        let initialOnline = networkMonitor.isConnected

        connectionStatus = initialOnline ? .connecting : .pausedOffline
        bannerError = initialOnline ? nil : "İnternet bağlantısı bekleniyor…"

        let stream = provider.start(
            apiKey: apiKey,
            symbols: activeSymbols,
            cachedPreviousCloses: pcSnapshot,
            cachedNYDate: nyDate
        )

        streamTask = Task { [weak self] in
            guard let self else { return }
            await self.provider.setNetworkAvailable(initialOnline)
            for await event in stream {
                if Task.isCancelled { break }
                self.handleProviderEvent(event)
            }
        }
    }

    private func handleNetworkChange(_ connected: Bool) async {
        await provider.setNetworkAvailable(connected)
        if !connected && hasAPIKey {
            connectionStatus = .pausedOffline
            bannerError = "İnternet bağlantısı kesildi — bekleniyor"
        } else if connected && hasAPIKey && connectionStatus == .pausedOffline {
            bannerError = nil
            connectionStatus = .connecting
        }
    }

    private func handleProviderEvent(_ event: ProviderEvent) {
        switch event {
        case .quotes(let updates):
            applyQuoteUpdates(updates)
        case .connectionChanged(let status):
            if !hasAPIKey, status != .missingAPIKey {
                return
            }
            if case .error(let existingMsg) = connectionStatus,
               existingMsg.lowercased().contains("anahtar"),
               status == .connected {
                return
            }
            connectionStatus = status
            switch status {
            case .connected:
                if let bannerError,
                   !bannerError.contains("API anahtarı") {
                    self.bannerError = nil
                }
            case .pausedOffline:
                bannerError = "İnternet bağlantısı kesildi — bekleniyor"
            case .error(let msg):
                bannerError = msg
            case .missingAPIKey:
                bannerError = "Finnhub API anahtarı gerekli — Ayarlar'dan ekleyin"
            case .connecting, .reconnecting:
                break
            }
        case .marketStatusChanged(let info):
            if info.isOpen {
                marketStatus = .open
            } else {
                marketStatus = .closed(reason: info.holiday)
            }
        case .invalidAPIKey:
            connectionStatus = .error("API anahtarı geçersiz")
            bannerError = "API anahtarı geçersiz — Ayarlar'dan güncelleyin"
            onRequireAPIKeySettings?()
        case .rateLimited(let retryAfterSeconds):
            bannerError = "Hız limiti (HTTP 429) — \(retryAfterSeconds) sn bekleniyor"
        case .transientError(let message):
            bannerError = message
        }
    }

    private func applyQuoteUpdates(_ updates: [QuoteUpdate]) {
        guard !updates.isEmpty else { return }

        let todayNY = MarketHoursHelper.nyDateString()
        if todayNY != cacheNYDate {
            cacheNYDate = todayNY
            previousClosesCache.removeAll()
        }

        let now = Date()
        for update in updates {
            let existing = quotesBySymbol[update.symbol]
            let prevPrice = existing?.price

            var flashDir = existing?.lastFlashDirection
            var flashDate = existing?.lastFlashDate
            if let prevPrice, update.price != prevPrice {
                flashDir = update.price > prevPrice ? .up : .down
                flashDate = now
            }

            if let pc = update.previousClose, pc > 0 {
                previousClosesCache[update.symbol] = pc
            }
            let effectivePC = update.previousClose ?? previousClosesCache[update.symbol] ?? existing?.previousClose

            let computedChange: Double?
            let computedPercent: Double?
            if let c = update.change, let p = update.percentChange {
                computedChange = c
                computedPercent = p
            } else if let effectivePC, effectivePC > 0 {
                let diff = update.price - effectivePC
                computedChange = diff
                computedPercent = (diff / effectivePC) * 100.0
            } else {
                computedChange = existing?.change
                computedPercent = existing?.percentChange
            }

            let isWS = (update.source == .webSocket) || isWebSocketSymbol(update.symbol)

            quotesBySymbol[update.symbol] = StockQuote(
                symbol: update.symbol,
                price: update.price,
                previousClose: effectivePC,
                change: computedChange,
                percentChange: computedPercent,
                updatedAt: update.timestamp,
                isWebSocket: isWS,
                lastFlashDirection: flashDir,
                lastFlashDate: flashDate
            )
        }

        lastUpdatedAt = now
        if let bannerError, !bannerError.contains("API anahtarı") {
            self.bannerError = nil
        }

        rebuildDisplayedQuotes()
        cacheStore.scheduleSave(makeDiskPayload())
    }

    private func ensurePlaceholdersForActiveSymbols() {
        let active = orderedActiveSymbols
        let wsSet = Set(active.prefix(FinnhubProvider.maxWebSocketSymbols))

        for symbol in active {
            if var existing = quotesBySymbol[symbol] {
                existing.isWebSocket = wsSet.contains(symbol)
                quotesBySymbol[symbol] = existing
            } else {
                quotesBySymbol[symbol] = StockQuote(
                    symbol: symbol,
                    price: nil,
                    previousClose: previousClosesCache[symbol],
                    change: nil,
                    percentChange: nil,
                    updatedAt: nil,
                    isWebSocket: wsSet.contains(symbol)
                )
            }
        }
    }

    private func rebuildDisplayedQuotes() {
        let active = orderedActiveSymbols
        let total = active.count
        wsSymbolCount = min(total, FinnhubProvider.maxWebSocketSymbols)
        restSymbolCount = max(0, total - wsSymbolCount)

        let pinnedQQQ: StockQuote?
        let restSymbols: [String]
        if settings.showQQQ, active.first == DefaultNasdaq100.qqq.symbol {
            pinnedQQQ = quotesBySymbol[DefaultNasdaq100.qqq.symbol] ?? StockQuote(symbol: DefaultNasdaq100.qqq.symbol, isWebSocket: true)
            restSymbols = Array(active.dropFirst())
        } else {
            pinnedQQQ = nil
            restSymbols = active
        }

        var items = restSymbols.map { sym in
            quotesBySymbol[sym] ?? StockQuote(symbol: sym, isWebSocket: isWebSocketSymbol(sym))
        }

        switch settings.sortOrder {
        case .weight:
            break
        case .alphabetical:
            items.sort { $0.symbol < $1.symbol }
        case .topGainers:
            items.sort { lhs, rhs in
                let lp = lhs.percentChange ?? -Double.greatestFiniteMagnitude
                let rp = rhs.percentChange ?? -Double.greatestFiniteMagnitude
                if lp != rp { return lp > rp }
                return lhs.symbol < rhs.symbol
            }
        case .topLosers:
            items.sort { lhs, rhs in
                let lp = lhs.percentChange ?? Double.greatestFiniteMagnitude
                let rp = rhs.percentChange ?? Double.greatestFiniteMagnitude
                if lp != rp { return lp < rp }
                return lhs.symbol < rhs.symbol
            }
        }

        if let pinnedQQQ {
            items.insert(pinnedQQQ, at: 0)
        }

        displayedQuotes = items
    }

    private func makeDiskPayload() -> CachedQuoteDiskPayload {
        var entries: [String: CachedQuoteEntry] = [:]
        entries.reserveCapacity(quotesBySymbol.count)
        for (sym, quote) in quotesBySymbol where quote.price != nil {
            entries[sym] = CachedQuoteEntry(from: quote)
        }
        return CachedQuoteDiskPayload(
            nyDate: cacheNYDate,
            previousCloses: previousClosesCache,
            lastQuotes: entries
        )
    }
}
