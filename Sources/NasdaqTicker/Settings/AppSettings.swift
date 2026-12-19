import AppKit
import Foundation
import ServiceManagement

public struct ScreenInfo: Identifiable, Hashable {
    public let id: String
    public let name: String
}

@MainActor
public final class AppSettings: ObservableObject {
    private enum Keys {
        static let position = "nasdaqTicker.position"
        static let customOriginY = "nasdaqTicker.customOriginY"
        static let selectedScreenID = "nasdaqTicker.selectedScreenID"
        static let scrollSpeed = "nasdaqTicker.scrollSpeed"
        static let barHeight = "nasdaqTicker.barHeight"
        static let backgroundOpacity = "nasdaqTicker.backgroundOpacity"
        static let fontSize = "nasdaqTicker.fontSize"
        static let sortOrder = "nasdaqTicker.sortOrder"
        static let showQQQ = "nasdaqTicker.showQQQ"
        static let isScrollPaused = "nasdaqTicker.isScrollPaused"
        static let openStockOnClick = "nasdaqTicker.openStockOnClick"
        static let quoteWebSite = "nasdaqTicker.quoteWebSite"
    }

    private let defaults: UserDefaults

    @Published public var position: TickerPosition {
        didSet { defaults.set(position.rawValue, forKey: Keys.position) }
    }

    @Published public var customOriginY: Double? {
        didSet {
            if let customOriginY {
                defaults.set(customOriginY, forKey: Keys.customOriginY)
            } else {
                defaults.removeObject(forKey: Keys.customOriginY)
            }
        }
    }

    @Published public var selectedScreenID: String {
        didSet { defaults.set(selectedScreenID, forKey: Keys.selectedScreenID) }
    }

    @Published public var scrollSpeed: Double {
        didSet {
            let clamped = min(max(scrollSpeed, 20), 180)
            if clamped != scrollSpeed {
                scrollSpeed = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.scrollSpeed)
        }
    }

    @Published public var barHeight: Double {
        didSet {
            let clamped = min(max(barHeight, 26), 44)
            if clamped != barHeight {
                barHeight = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.barHeight)
        }
    }

    @Published public var backgroundOpacity: Double {
        didSet {
            let clamped = min(max(backgroundOpacity, 0.30), 1.0)
            if clamped != backgroundOpacity {
                backgroundOpacity = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.backgroundOpacity)
        }
    }

    @Published public var fontSize: Double {
        didSet {
            let clamped = min(max(fontSize, 10), 18)
            if clamped != fontSize {
                fontSize = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.fontSize)
        }
    }

    @Published public var sortOrder: TickerSortOrder {
        didSet { defaults.set(sortOrder.rawValue, forKey: Keys.sortOrder) }
    }

    @Published public var showQQQ: Bool {
        didSet { defaults.set(showQQQ, forKey: Keys.showQQQ) }
    }

    @Published public var isScrollPaused: Bool {
        didSet { defaults.set(isScrollPaused, forKey: Keys.isScrollPaused) }
    }

    @Published public var openStockOnClick: Bool {
        didSet { defaults.set(openStockOnClick, forKey: Keys.openStockOnClick) }
    }

    @Published public var quoteWebSite: QuoteWebSite {
        didSet { defaults.set(quoteWebSite.rawValue, forKey: Keys.quoteWebSite) }
    }

    @Published public var isEditingPosition: Bool = false
    @Published public var isPointerOverStrip: Bool = false
    @Published public var launchAtLogin: Bool

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawPos = defaults.string(forKey: Keys.position),
           let parsedPos = TickerPosition(rawValue: rawPos) {
            self.position = parsedPos
        } else {
            self.position = .top
        }

        if defaults.object(forKey: Keys.customOriginY) != nil {
            self.customOriginY = defaults.double(forKey: Keys.customOriginY)
        } else {
            self.customOriginY = nil
        }

        self.selectedScreenID = defaults.string(forKey: Keys.selectedScreenID) ?? "main"

        let savedSpeed = defaults.object(forKey: Keys.scrollSpeed) != nil
            ? defaults.double(forKey: Keys.scrollSpeed)
            : 60.0
        self.scrollSpeed = min(max(savedSpeed, 20), 180)

        let savedHeight = defaults.object(forKey: Keys.barHeight) != nil
            ? defaults.double(forKey: Keys.barHeight)
            : 30.0
        self.barHeight = min(max(savedHeight, 26), 44)

        let savedOpacity = defaults.object(forKey: Keys.backgroundOpacity) != nil
            ? defaults.double(forKey: Keys.backgroundOpacity)
            : 0.85
        self.backgroundOpacity = min(max(savedOpacity, 0.30), 1.0)

        let savedFont = defaults.object(forKey: Keys.fontSize) != nil
            ? defaults.double(forKey: Keys.fontSize)
            : 13.0
        self.fontSize = min(max(savedFont, 10), 18)

        if let rawSort = defaults.string(forKey: Keys.sortOrder),
           let parsedSort = TickerSortOrder(rawValue: rawSort) {
            self.sortOrder = parsedSort
        } else {
            self.sortOrder = .weight
        }

        self.showQQQ = defaults.object(forKey: Keys.showQQQ) != nil
            ? defaults.bool(forKey: Keys.showQQQ)
            : false

        self.isScrollPaused = defaults.object(forKey: Keys.isScrollPaused) != nil
            ? defaults.bool(forKey: Keys.isScrollPaused)
            : false

        self.openStockOnClick = defaults.object(forKey: Keys.openStockOnClick) != nil
            ? defaults.bool(forKey: Keys.openStockOnClick)
            : true

        if let rawSite = defaults.string(forKey: Keys.quoteWebSite),
           let parsedSite = QuoteWebSite(rawValue: rawSite) {
            self.quoteWebSite = parsedSite
        } else {
            self.quoteWebSite = .yahooFinance
        }

        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    public func refreshLaunchAtLoginStatus() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    @discardableResult
    public func setLaunchAtLogin(_ enabled: Bool) -> String? {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            return nil
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            return "Girişte başlatma güncellenemedi: \(error.localizedDescription)"
        }
    }

    public static func screenIdentifier(for screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return String(number.uint32Value)
        }
        return screen.localizedName
    }

    public static func availableScreens() -> [ScreenInfo] {
        var result: [ScreenInfo] = [ScreenInfo(id: "main", name: "Ana Ekran (Otomatik)")]
        for (index, screen) in NSScreen.screens.enumerated() {
            let id = screenIdentifier(for: screen)
            let name = "\(screen.localizedName) (\(Int(screen.frame.width))×\(Int(screen.frame.height)))"
            if !result.contains(where: { $0.id == id }) {
                result.append(ScreenInfo(id: id, name: index == 0 ? "\(name) • Birincil" : name))
            }
        }
        return result
    }

    public static func targetScreen(for id: String) -> NSScreen? {
        if id != "main",
           let matched = NSScreen.screens.first(where: { screenIdentifier(for: $0) == id }) {
            return matched
        }
        return NSScreen.screens.first ?? NSScreen.main
    }
}
