import Foundation

public struct StockConstituent: Codable, Identifiable, Hashable, Sendable {
    public var id: String { symbol }
    public let symbol: String
    public let name: String
    public let weight: Double

    public init(symbol: String, name: String, weight: Double) {
        self.symbol = symbol.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name
        self.weight = weight
    }
}

public enum FlashDirection: String, Codable, Sendable {
    case up
    case down
}

public struct StockQuote: Codable, Identifiable, Equatable, Sendable {
    public var id: String { symbol }
    public let symbol: String
    public var price: Double?
    public var previousClose: Double?
    public var change: Double?
    public var percentChange: Double?
    public var updatedAt: Date?
    public var isWebSocket: Bool
    public var lastFlashDirection: FlashDirection?
    public var lastFlashDate: Date?

    public init(
        symbol: String,
        price: Double? = nil,
        previousClose: Double? = nil,
        change: Double? = nil,
        percentChange: Double? = nil,
        updatedAt: Date? = nil,
        isWebSocket: Bool = false,
        lastFlashDirection: FlashDirection? = nil,
        lastFlashDate: Date? = nil
    ) {
        self.symbol = symbol
        self.price = price
        self.previousClose = previousClose
        self.change = change
        self.percentChange = percentChange
        self.updatedAt = updatedAt
        self.isWebSocket = isWebSocket
        self.lastFlashDirection = lastFlashDirection
        self.lastFlashDate = lastFlashDate
    }
}

public enum StatusTone: Sendable, Equatable {
    case green
    case yellow
    case red
    case gray
}

public enum ConnectionStatus: Equatable, Sendable {
    case connected
    case connecting
    case reconnecting(attempt: Int)
    case pausedOffline
    case error(String)
    case missingAPIKey

    public var tone: StatusTone {
        switch self {
        case .connected:
            return .green
        case .connecting, .reconnecting:
            return .yellow
        case .pausedOffline:
            return .gray
        case .error, .missingAPIKey:
            return .red
        }
    }

    public var displayText: String {
        switch self {
        case .connected:
            return "Canlı"
        case .connecting:
            return "Bağlanıyor…"
        case .reconnecting(let attempt):
            return "Yeniden bağlanıyor (#\(attempt))…"
        case .pausedOffline:
            return "Çevrimdışı"
        case .error(let message):
            return "Hata: \(message)"
        case .missingAPIKey:
            return "API anahtarı gerekli"
        }
    }
}

public enum MarketSessionState: Equatable, Sendable {
    case open
    case closed(reason: String?)

    public var isOpen: Bool {
        if case .open = self { return true }
        return false
    }

    public var badgeText: String {
        switch self {
        case .open:
            return "AÇIK"
        case .closed:
            return "KAPALI"
        }
    }

    public var detailText: String {
        switch self {
        case .open:
            return "Piyasa Açık"
        case .closed(let reason):
            if let reason, !reason.isEmpty {
                return "Piyasa Kapalı (\(reason))"
            }
            return "Piyasa Kapalı"
        }
    }
}

public enum TickerPosition: String, CaseIterable, Codable, Identifiable, Sendable {
    case top
    case bottom
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .top:
            return "Ekranın Üstü"
        case .bottom:
            return "Ekranın Altı"
        case .custom:
            return "Özel Konum"
        }
    }
}

public enum TickerSortOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case weight
    case alphabetical
    case topGainers
    case topLosers

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .weight:
            return "Endeks Ağırlığı"
        case .alphabetical:
            return "Alfabetik (A–Z)"
        case .topGainers:
            return "En Çok Yükselen"
        case .topLosers:
            return "En Çok Düşen"
        }
    }
}

public enum QuoteWebSite: String, CaseIterable, Codable, Identifiable, Sendable {
    case yahooFinance
    case googleFinance
    case tradingView
    case finviz
    case bloomberg

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .yahooFinance:
            return "Yahoo Finance"
        case .googleFinance:
            return "Google Finance"
        case .tradingView:
            return "TradingView (Grafik)"
        case .finviz:
            return "Finviz"
        case .bloomberg:
            return "Bloomberg"
        }
    }

    public func url(for symbol: String) -> URL? {
        let raw = symbol.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let normalized = (self == .yahooFinance) ? raw.replacingOccurrences(of: ".", with: "-") : raw
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        guard let encoded = normalized.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        switch self {
        case .yahooFinance:
            return URL(string: "https://finance.yahoo.com/quote/\(encoded)")
        case .googleFinance:
            return URL(string: "https://www.google.com/finance/quote/\(encoded):NASDAQ")
        case .tradingView:
            return URL(string: "https://www.tradingview.com/chart/?symbol=\(encoded)")
        case .finviz:
            return URL(string: "https://finviz.com/quote.ashx?t=\(encoded)")
        case .bloomberg:
            return URL(string: "https://www.bloomberg.com/quote/\(encoded):US")
        }
    }

    public var indexURL: URL? {
        switch self {
        case .yahooFinance:
            return URL(string: "https://finance.yahoo.com/quote/%5ENDX")
        case .googleFinance:
            return URL(string: "https://www.google.com/finance/quote/NDX:INDEXNASDAQ")
        case .tradingView:
            return URL(string: "https://www.tradingview.com/chart/?symbol=NASDAQ:NDX")
        case .finviz:
            return URL(string: "https://finviz.com/quote.ashx?t=QQQ")
        case .bloomberg:
            return URL(string: "https://www.bloomberg.com/quote/NDX:IND")
        }
    }
}

public enum QuoteSource: Sendable, Equatable {
    case webSocket
    case rest
    case cache
}

public struct QuoteUpdate: Sendable {
    public let symbol: String
    public let price: Double
    public let previousClose: Double?
    public let change: Double?
    public let percentChange: Double?
    public let timestamp: Date
    public let source: QuoteSource

    public init(
        symbol: String,
        price: Double,
        previousClose: Double? = nil,
        change: Double? = nil,
        percentChange: Double? = nil,
        timestamp: Date,
        source: QuoteSource
    ) {
        self.symbol = symbol
        self.price = price
        self.previousClose = previousClose
        self.change = change
        self.percentChange = percentChange
        self.timestamp = timestamp
        self.source = source
    }
}

public struct MarketStatusInfo: Sendable, Equatable {
    public let isOpen: Bool
    public let session: String?
    public let holiday: String?
    public let checkedAt: Date

    public init(isOpen: Bool, session: String?, holiday: String?, checkedAt: Date) {
        self.isOpen = isOpen
        self.session = session
        self.holiday = holiday
        self.checkedAt = checkedAt
    }
}

public enum ProviderEvent: Sendable {
    case quotes([QuoteUpdate])
    case connectionChanged(ConnectionStatus)
    case marketStatusChanged(MarketStatusInfo)
    case invalidAPIKey
    case rateLimited(retryAfterSeconds: Int)
    case transientError(String)
}

public enum ProviderError: Error, LocalizedError, Sendable, Equatable {
    case invalidAPIKey
    case rateLimited
    case networkUnavailable
    case httpError(Int)
    case decodingError
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidAPIKey:
            return "Finnhub API anahtarı geçersiz veya yetkisiz."
        case .rateLimited:
            return "Finnhub hız limiti aşıldı (HTTP 429). 60 sn bekleniyor."
        case .networkUnavailable:
            return "İnternet bağlantısı yok."
        case .httpError(let code):
            return "Sunucu hatası (HTTP \(code))."
        case .decodingError:
            return "Finnhub verisi çözümlenemedi."
        case .cancelled:
            return "İstek iptal edildi."
        }
    }
}

// MARK: - Finnhub API DTOs

public struct FinnhubQuoteResponse: Codable, Sendable {
    public let c: Double?
    public let d: Double?
    public let dp: Double?
    public let h: Double?
    public let l: Double?
    public let o: Double?
    public let pc: Double?
    public let t: Int64?
}

public struct FinnhubMarketStatusResponse: Codable, Sendable {
    public let exchange: String?
    public let holiday: String?
    public let isOpen: Bool?
    public let session: String?
    public let timezone: String?
    public let t: Int64?
}

public struct FinnhubWSMessage: Codable, Sendable {
    public let type: String
    public let data: [FinnhubWSTrade]?
    public let msg: String?
}

public struct FinnhubWSTrade: Codable, Sendable {
    public let s: String
    public let p: Double
    public let t: Int64
    public let v: Double?
}
