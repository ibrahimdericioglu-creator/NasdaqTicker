import Foundation

public final class FinnhubProvider: QuoteProvider, @unchecked Sendable {
    public static let maxWebSocketSymbols = 50

    private let coordinator: FinnhubCoordinator

    public init(
        session: URLSession = .shared,
        rateLimiter: RateLimiter = RateLimiter()
    ) {
        self.coordinator = FinnhubCoordinator(session: session, rateLimiter: rateLimiter)
    }

    public func start(
        apiKey: String,
        symbols: [String],
        cachedPreviousCloses: [String: Double],
        cachedNYDate: String
    ) -> AsyncStream<ProviderEvent> {
        let coordinator = self.coordinator
        return AsyncStream { continuation in
            let setupTask = Task {
                await coordinator.start(
                    apiKey: apiKey,
                    symbols: symbols,
                    cachedPreviousCloses: cachedPreviousCloses,
                    cachedNYDate: cachedNYDate,
                    continuation: continuation
                )
            }
            continuation.onTermination = { _ in
                setupTask.cancel()
                Task {
                    await coordinator.stop()
                }
            }
        }
    }

    public func stop() async {
        await coordinator.stop()
    }

    public func updateSymbols(_ symbols: [String]) async {
        await coordinator.updateSymbols(symbols)
    }

    public func handleSystemWake() async {
        await coordinator.handleSystemWake()
    }

    public func setNetworkAvailable(_ available: Bool) async {
        await coordinator.setNetworkAvailable(available)
    }

    public func validateAPIKey(_ apiKey: String) async -> Result<Void, ProviderError> {
        await coordinator.validateAPIKey(apiKey)
    }
}

private actor FinnhubCoordinator {
    private let session: URLSession
    private let rateLimiter: RateLimiter
    private let tradeBuffer = TradeBuffer()
    private let decoder = JSONDecoder()

    private var continuation: AsyncStream<ProviderEvent>.Continuation?
    private var apiKey: String = ""
    private var isRunning: Bool = false
    private var isInvalidKey: Bool = false
    private var isNetworkAvailable: Bool = true
    private var isMarketOpen: Bool = MarketHoursHelper.isRegularMarketHours()

    private var orderedSymbols: [String] = []
    private var wsSymbols: [String] = []
    private var restOnlySymbols: [String] = []

    private var previousCloses: [String: Double] = [:]
    private var previousCloseNYDate: String = MarketHoursHelper.nyDateString()

    private var webSocketTask: URLSessionWebSocketTask?
    private var subscribedWSSymbols: Set<String> = []
    private var wsReconnectAttempt: Int = 0

    private var marketStatusTask: Task<Void, Never>?
    private var webSocketLoopTask: Task<Void, Never>?
    private var tradeFlushTask: Task<Void, Never>?
    private var restLoopTask: Task<Void, Never>?

    init(session: URLSession, rateLimiter: RateLimiter) {
        self.session = session
        self.rateLimiter = rateLimiter
    }

    func start(
        apiKey: String,
        symbols: [String],
        cachedPreviousCloses: [String: Double],
        cachedNYDate: String,
        continuation: AsyncStream<ProviderEvent>.Continuation
    ) async {
        await stopInternal(finishStream: true)

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.continuation = continuation
        self.apiKey = trimmedKey
        self.isInvalidKey = false
        self.wsReconnectAttempt = 0

        let todayNY = MarketHoursHelper.nyDateString()
        if cachedNYDate == todayNY {
            self.previousCloses = cachedPreviousCloses
        } else {
            self.previousCloses = [:]
        }
        self.previousCloseNYDate = todayNY
        self.isMarketOpen = MarketHoursHelper.isRegularMarketHours()

        applySymbolPartition(symbols)
        await rateLimiter.reset()

        guard !trimmedKey.isEmpty else {
            emit(.connectionChanged(.missingAPIKey))
            return
        }

        isRunning = true
        emit(.connectionChanged(.connecting))

        marketStatusTask = Task { [weak self] in
            await self?.runMarketStatusLoop()
        }
        tradeFlushTask = Task { [weak self] in
            await self?.runTradeFlushLoop()
        }
        webSocketLoopTask = Task { [weak self] in
            await self?.runWebSocketLoop()
        }
        restLoopTask = Task { [weak self] in
            await self?.runRESTLoop()
        }
    }

    func stop() async {
        await stopInternal(finishStream: true)
    }

    private func stopInternal(finishStream: Bool) async {
        isRunning = false

        marketStatusTask?.cancel()
        webSocketLoopTask?.cancel()
        tradeFlushTask?.cancel()
        restLoopTask?.cancel()

        marketStatusTask = nil
        webSocketLoopTask = nil
        tradeFlushTask = nil
        restLoopTask = nil

        disconnectWebSocket()
        await tradeBuffer.clear()

        if finishStream {
            continuation?.finish()
            continuation = nil
        }
    }

    func updateSymbols(_ symbols: [String]) async {
        let oldWS = wsSymbols
        applySymbolPartition(symbols)
        guard isRunning, !isInvalidKey else { return }

        if oldWS != wsSymbols {
            await syncWebSocketSubscriptions()
        }
    }

    func handleSystemWake() async {
        guard isRunning, !isInvalidKey else { return }
        wsReconnectAttempt = 0
        disconnectWebSocket()

        if isNetworkAvailable {
            emit(.connectionChanged(.connecting))
            await refreshMarketStatusOnce()
            restartWebSocketLoop()
        }
    }

    func setNetworkAvailable(_ available: Bool) async {
        let changed = (isNetworkAvailable != available)
        isNetworkAvailable = available
        guard isRunning, !isInvalidKey, changed else { return }

        if !available {
            disconnectWebSocket()
            emit(.connectionChanged(.pausedOffline))
        } else {
            wsReconnectAttempt = 0
            emit(.connectionChanged(.connecting))
            await refreshMarketStatusOnce()
            restartWebSocketLoop()
        }
    }

    func validateAPIKey(_ candidateKey: String) async -> Result<Void, ProviderError> {
        let trimmed = candidateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.invalidAPIKey)
        }
        guard var components = URLComponents(string: "https://finnhub.io/api/v1/quote") else {
            return .failure(.decodingError)
        }
        components.queryItems = [URLQueryItem(name: "symbol", value: "AAPL")]
        guard let url = components.url else {
            return .failure(.decodingError)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue(trimmed, forHTTPHeaderField: "X-Finnhub-Token")

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return .failure(.httpError(-1))
            }
            switch httpResponse.statusCode {
            case 200...299:
                guard (try? decoder.decode(FinnhubQuoteResponse.self, from: data)) != nil else {
                    return .failure(.decodingError)
                }
                return .success(())
            case 401, 403:
                return .failure(.invalidAPIKey)
            case 429:
                return .failure(.rateLimited)
            default:
                return .failure(.httpError(httpResponse.statusCode))
            }
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            if let urlErr = error as? URLError, urlErr.code == .notConnectedToInternet {
                return .failure(.networkUnavailable)
            }
            return .failure(.httpError(-1))
        }
    }

    // MARK: - Internal Coordination

    private func applySymbolPartition(_ symbols: [String]) {
        var seen = Set<String>()
        var unique: [String] = []
        unique.reserveCapacity(symbols.count)
        for s in symbols {
            let clean = s.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, !seen.contains(clean) else { continue }
            seen.insert(clean)
            unique.append(clean)
        }
        orderedSymbols = unique
        // Hard-enforce Finnhub free plan 50-symbol WebSocket limit
        wsSymbols = Array(unique.prefix(FinnhubProvider.maxWebSocketSymbols))
        restOnlySymbols = Array(unique.dropFirst(FinnhubProvider.maxWebSocketSymbols))
    }

    private func emit(_ event: ProviderEvent) {
        continuation?.yield(event)
    }

    private func checkNYDayRollover() {
        let today = MarketHoursHelper.nyDateString()
        if today != previousCloseNYDate {
            previousCloseNYDate = today
            previousCloses.removeAll()
        }
    }

    private func handleInvalidAPIKey() async {
        isInvalidKey = true
        emit(.invalidAPIKey)
        emit(.connectionChanged(.error("API anahtarı geçersiz")))
        await stopInternal(finishStream: false)
    }

    // MARK: - Market Status Loop

    private func runMarketStatusLoop() async {
        while isRunning && !isInvalidKey && !Task.isCancelled {
            if isNetworkAvailable {
                await refreshMarketStatusOnce()
            }
            try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
        }
    }

    private func refreshMarketStatusOnce() async {
        checkNYDayRollover()
        guard isRunning, !isInvalidKey, isNetworkAvailable else { return }

        guard var components = URLComponents(string: "https://finnhub.io/api/v1/stock/market-status") else {
            return
        }
        components.queryItems = [URLQueryItem(name: "exchange", value: "US")]
        guard let url = components.url else { return }

        do {
            let status: FinnhubMarketStatusResponse = try await performAuthorizedGET(url: url, as: FinnhubMarketStatusResponse.self)
            let openNow = status.isOpen ?? MarketHoursHelper.isRegularMarketHours()
            let wasOpen = isMarketOpen
            isMarketOpen = openNow
            emit(.marketStatusChanged(
                MarketStatusInfo(
                    isOpen: openNow,
                    session: status.session,
                    holiday: status.holiday,
                    checkedAt: Date()
                )
            ))
            if openNow != wasOpen {
                if openNow {
                    restartWebSocketLoop()
                } else {
                    disconnectWebSocket()
                }
            }
        } catch ProviderError.invalidAPIKey {
            await handleInvalidAPIKey()
        } catch ProviderError.rateLimited {
            await rateLimiter.recordRateLimitHit(cooldownSeconds: 60)
            emit(.rateLimited(retryAfterSeconds: 60))
        } catch is CancellationError {
            return
        } catch {
            let fallbackOpen = MarketHoursHelper.isRegularMarketHours()
            isMarketOpen = fallbackOpen
            emit(.marketStatusChanged(
                MarketStatusInfo(
                    isOpen: fallbackOpen,
                    session: nil,
                    holiday: nil,
                    checkedAt: Date()
                )
            ))
        }
    }

    // MARK: - WebSocket Loop

    private func restartWebSocketLoop() {
        webSocketLoopTask?.cancel()
        disconnectWebSocket()
        guard isRunning, !isInvalidKey else { return }
        webSocketLoopTask = Task { [weak self] in
            await self?.runWebSocketLoop()
        }
    }

    private func runWebSocketLoop() async {
        let backoffDelays: [UInt64] = [1, 2, 4, 8, 16, 32, 60]

        while isRunning && !isInvalidKey && !Task.isCancelled {
            if !isNetworkAvailable {
                disconnectWebSocket()
                emit(.connectionChanged(.pausedOffline))
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }

            if !isMarketOpen {
                disconnectWebSocket()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                continue
            }

            if wsSymbols.isEmpty {
                disconnectWebSocket()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }

            let connectedCleanly = await connectAndStreamWebSocket()
            if !isRunning || isInvalidKey || Task.isCancelled {
                break
            }

            if !isNetworkAvailable {
                emit(.connectionChanged(.pausedOffline))
                continue
            }

            if !isMarketOpen {
                continue
            }

            if connectedCleanly {
                wsReconnectAttempt = 0
            } else {
                wsReconnectAttempt += 1
            }

            let delayIndex = min(max(0, wsReconnectAttempt - 1), backoffDelays.count - 1)
            let waitSeconds = backoffDelays[delayIndex]
            emit(.connectionChanged(.reconnecting(attempt: max(1, wsReconnectAttempt))))
            try? await Task.sleep(nanoseconds: waitSeconds * 1_000_000_000)
        }
    }

    private func connectAndStreamWebSocket() async -> Bool {
        disconnectWebSocket()

        var components = URLComponents()
        components.scheme = "wss"
        components.host = "ws.finnhub.io"
        components.queryItems = [URLQueryItem(name: "token", value: apiKey)]

        guard let wsURL = components.url else {
            emit(.connectionChanged(.error("WebSocket adresi oluşturulamadı")))
            return false
        }

        let task = session.webSocketTask(with: wsURL)
        self.webSocketTask = task
        self.subscribedWSSymbols = []
        task.resume()

        // Subscribe up to maxWebSocketSymbols (50)
        let targetSymbols = Array(wsSymbols.prefix(FinnhubProvider.maxWebSocketSymbols))
        for symbol in targetSymbols {
            guard isRunning, !isInvalidKey, !Task.isCancelled else {
                disconnectWebSocket()
                return false
            }
            let sent = await sendWSControlMessage(type: "subscribe", symbol: symbol, on: task)
            if !sent {
                disconnectWebSocket()
                return false
            }
            subscribedWSSymbols.insert(symbol)
        }

        wsReconnectAttempt = 0
        emit(.connectionChanged(.connected))

        let pingTask = Task { [weak task] in
            while let task, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25 * 1_000_000_000)
                if Task.isCancelled { break }
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    task.sendPing { _ in
                        cont.resume()
                    }
                }
            }
        }
        defer {
            pingTask.cancel()
        }

        while isRunning && !isInvalidKey && isNetworkAvailable && isMarketOpen && !Task.isCancelled {
            do {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    await handleWebSocketText(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        await handleWebSocketText(text)
                    }
                @unknown default:
                    break
                }
            } catch {
                if let urlErr = error as? URLError, urlErr.code == .userAuthenticationRequired {
                    await handleInvalidAPIKey()
                    return false
                }
                disconnectWebSocket()
                return false
            }
        }

        disconnectWebSocket()
        return true
    }

    private func syncWebSocketSubscriptions() async {
        guard let task = webSocketTask else { return }
        let desired = Set(wsSymbols.prefix(FinnhubProvider.maxWebSocketSymbols))
        let toRemove = subscribedWSSymbols.subtracting(desired)
        let toAdd = desired.subtracting(subscribedWSSymbols)

        for sym in toRemove {
            _ = await sendWSControlMessage(type: "unsubscribe", symbol: sym, on: task)
            subscribedWSSymbols.remove(sym)
        }
        for sym in toAdd {
            guard subscribedWSSymbols.count < FinnhubProvider.maxWebSocketSymbols else { break }
            let ok = await sendWSControlMessage(type: "subscribe", symbol: sym, on: task)
            if ok {
                subscribedWSSymbols.insert(sym)
            }
        }
    }

    private func sendWSControlMessage(type: String, symbol: String, on task: URLSessionWebSocketTask) async -> Bool {
        guard let payloadData = try? JSONSerialization.data(withJSONObject: ["type": type, "symbol": symbol]),
              let payloadString = String(data: payloadData, encoding: .utf8) else {
            return false
        }

        do {
            try await task.send(.string(payloadString))
            return true
        } catch {
            return false
        }
    }

    private func handleWebSocketText(_ text: String) async {
        guard let data = text.data(using: .utf8),
              let message = try? decoder.decode(FinnhubWSMessage.self, from: data) else {
            return
        }

        switch message.type {
        case "ping":
            return
        case "trade":
            guard let trades = message.data else { return }
            for trade in trades {
                await tradeBuffer.record(symbol: trade.s, price: trade.p, timestampMs: trade.t)
            }
        case "error":
            let errMsg = message.msg ?? "WebSocket hatası"
            if errMsg.lowercased().contains("invalid api key") || errMsg.lowercased().contains("unauthorized") {
                await handleInvalidAPIKey()
            } else {
                emit(.transientError(errMsg))
            }
        default:
            break
        }
    }

    private func disconnectWebSocket() {
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        subscribedWSSymbols.removeAll()
    }

    // MARK: - Trade Flush Loop (max 2 UI updates / sec)

    private func runTradeFlushLoop() async {
        while isRunning && !isInvalidKey && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard isRunning, !isInvalidKey, !Task.isCancelled else { break }

            let drained = await tradeBuffer.drain()
            guard !drained.isEmpty else { continue }

            checkNYDayRollover()
            var updates: [QuoteUpdate] = []
            updates.reserveCapacity(drained.count)

            for (symbol, trade) in drained {
                let pc = previousCloses[symbol]
                let change: Double?
                let percent: Double?
                if let pc, pc > 0 {
                    let diff = trade.price - pc
                    change = diff
                    percent = (diff / pc) * 100.0
                } else {
                    change = nil
                    percent = nil
                }

                updates.append(
                    QuoteUpdate(
                        symbol: symbol,
                        price: trade.price,
                        previousClose: pc,
                        change: change,
                        percentChange: percent,
                        timestamp: Date(timeIntervalSince1970: Double(trade.timestampMs) / 1000.0),
                        source: .webSocket
                    )
                )
            }

            emit(.quotes(updates))
        }
    }

    // MARK: - REST Quote Loop

    private func runRESTLoop() async {
        var restIndex = 0
        var lastClosedSweepDate: Date?

        while isRunning && !isInvalidKey && !Task.isCancelled {
            checkNYDayRollover()

            if !isNetworkAvailable {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }

            // Priority 1: fetch missing previous close (pc) for WebSocket symbols
            if let missingPCSymbol = wsSymbols.first(where: { previousCloses[$0] == nil }) {
                let ok = await fetchAndEmitQuoteWith429Retry(symbol: missingPCSymbol)
                if !ok && !isRunning { break }
                continue
            }

            // Priority 2: during closed hours, perform full sweep at most once every 5 minutes
            if !isMarketOpen {
                let now = Date()
                if let lastSweep = lastClosedSweepDate, now.timeIntervalSince(lastSweep) < 300.0 {
                    emit(.connectionChanged(.connected))
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    continue
                }

                let snapshotList = orderedSymbols
                for symbol in snapshotList {
                    if !isRunning || isInvalidKey || !isNetworkAvailable || isMarketOpen || Task.isCancelled {
                        break
                    }
                    _ = await fetchAndEmitQuoteWith429Retry(symbol: symbol)
                }

                if isRunning && !isInvalidKey && !isMarketOpen {
                    lastClosedSweepDate = Date()
                    emit(.connectionChanged(.connected))
                }
                continue
            }

            // Market is open: reset closed sweep timer and round-robin REST-only symbols
            lastClosedSweepDate = nil
            if restOnlySymbols.isEmpty {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }

            if restIndex >= restOnlySymbols.count {
                restIndex = 0
            }
            let symbol = restOnlySymbols[restIndex]
            let fetched = await fetchAndEmitQuoteWith429Retry(symbol: symbol)
            if fetched {
                restIndex += 1
            }
        }
    }

    private func fetchAndEmitQuoteWith429Retry(symbol: String) async -> Bool {
        while isRunning && !isInvalidKey && !Task.isCancelled {
            if !isNetworkAvailable {
                return false
            }

            guard var components = URLComponents(string: "https://finnhub.io/api/v1/quote") else {
                return false
            }
            components.queryItems = [URLQueryItem(name: "symbol", value: symbol)]
            guard let url = components.url else { return false }

            do {
                let quote: FinnhubQuoteResponse = try await performAuthorizedGET(url: url, as: FinnhubQuoteResponse.self)
                if let pc = quote.pc, pc > 0 {
                    previousCloses[symbol] = pc
                }

                if let price = quote.c, price > 0 {
                    let pcValue = (quote.pc ?? 0) > 0 ? quote.pc : previousCloses[symbol]
                    let changeValue: Double?
                    let percentValue: Double?
                    if let d = quote.d, let dp = quote.dp {
                        changeValue = d
                        percentValue = dp
                    } else if let pcValue, pcValue > 0 {
                        let diff = price - pcValue
                        changeValue = diff
                        percentValue = (diff / pcValue) * 100.0
                    } else {
                        changeValue = nil
                        percentValue = nil
                    }

                    let ts: Date
                    if let t = quote.t, t > 0 {
                        ts = Date(timeIntervalSince1970: TimeInterval(t))
                    } else {
                        ts = Date()
                    }

                    emit(.quotes([
                        QuoteUpdate(
                            symbol: symbol,
                            price: price,
                            previousClose: pcValue,
                            change: changeValue,
                            percentChange: percentValue,
                            timestamp: ts,
                            source: .rest
                        )
                    ]))
                }
                if webSocketTask != nil || !isMarketOpen {
                    emit(.connectionChanged(.connected))
                }
                return true
            } catch ProviderError.invalidAPIKey {
                await handleInvalidAPIKey()
                return false
            } catch ProviderError.rateLimited {
                // Do not drop symbol: wait 60s, slow rate limiter, and retry the exact same symbol
                await rateLimiter.recordRateLimitHit(cooldownSeconds: 60)
                emit(.rateLimited(retryAfterSeconds: 60))
                emit(.connectionChanged(.error("Hız limiti (429), 60 sn bekleniyor")))
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                continue
            } catch is CancellationError {
                return false
            } catch {
                // Transient error on a single quote; wait briefly and continue
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                return false
            }
        }
        return false
    }

    private func performAuthorizedGET<T: Decodable>(url: URL, as type: T.Type) async throws -> T {
        try await rateLimiter.acquire()
        try Task.checkCancellation()

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue(apiKey, forHTTPHeaderField: "X-Finnhub-Token")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ProviderError.httpError(-1)
        }

        switch httpResponse.statusCode {
        case 200...299:
            await rateLimiter.recordSuccess()
            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                throw ProviderError.decodingError
            }
        case 401, 403:
            throw ProviderError.invalidAPIKey
        case 429:
            throw ProviderError.rateLimited
        default:
            throw ProviderError.httpError(httpResponse.statusCode)
        }
    }
}
