import AppKit
import SwiftUI

@MainActor
final class WindowCoordinator {
    private var settingsWindow: NSWindow?
    private let settings: AppSettings
    private let viewModel: TickerViewModel

    init(settings: AppSettings, viewModel: TickerViewModel) {
        self.settings = settings
        self.viewModel = viewModel
    }

    func showSettings() {
        if let settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(settings: settings, viewModel: viewModel)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "NASDAQ-100 Ticker Ayarları"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 580, height: 470))
        window.center()
        window.isReleasedWhenClosed = false
        self.settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

@MainActor
final class AppContainer: ObservableObject {
    static let shared = AppContainer()

    let settings: AppSettings
    let viewModel: TickerViewModel
    let panelController: TickerPanelController
    let windowCoordinator: WindowCoordinator

    private init() {
        let settings = AppSettings()
        let viewModel = TickerViewModel(settings: settings)
        let panelController = TickerPanelController(settings: settings, viewModel: viewModel)
        let windowCoordinator = WindowCoordinator(settings: settings, viewModel: viewModel)

        self.settings = settings
        self.viewModel = viewModel
        self.panelController = panelController
        self.windowCoordinator = windowCoordinator

        viewModel.onRequireAPIKeySettings = { [weak windowCoordinator] in
            Task { @MainActor in
                windowCoordinator?.showSettings()
            }
        }
    }

    func start() {
        panelController.showPanel()
        viewModel.start()
    }

    func stopSyncOnTerminate() {
        viewModel.prepareForTermination()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
        Task { @MainActor in
            AppContainer.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppContainer.shared.stopSyncOnTerminate()
        }
    }
}

private enum StatusDotImage {
    static func image(for tone: StatusTone) -> NSImage {
        let size = NSSize(width: 8, height: 8)
        let img = NSImage(size: size, flipped: false) { rect in
            let color: NSColor
            switch tone {
            case .green:
                color = NSColor(calibratedRed: 0.18, green: 0.85, blue: 0.42, alpha: 1.0)
            case .yellow:
                color = NSColor(calibratedRed: 0.96, green: 0.74, blue: 0.18, alpha: 1.0)
            case .red:
                color = NSColor(calibratedRed: 0.95, green: 0.28, blue: 0.28, alpha: 1.0)
            case .gray:
                color = NSColor.systemGray
            }
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }
}

private enum NasdaqMenuBarIcon {
    static func image() -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()

            // Left front rising ribbon + rounded top fold
            let left = NSBezierPath()
            left.move(to: NSPoint(x: 1.10, y: 1.90))
            left.line(to: NSPoint(x: 3.65, y: 1.90))
            left.line(to: NSPoint(x: 5.82, y: 9.00))
            left.curve(
                to: NSPoint(x: 6.86, y: 10.28),
                controlPoint1: NSPoint(x: 6.02, y: 9.66),
                controlPoint2: NSPoint(x: 6.36, y: 10.12)
            )
            left.curve(
                to: NSPoint(x: 4.98, y: 11.95),
                controlPoint1: NSPoint(x: 6.56, y: 11.42),
                controlPoint2: NSPoint(x: 5.84, y: 11.95)
            )
            left.curve(
                to: NSPoint(x: 3.40, y: 9.50),
                controlPoint1: NSPoint(x: 4.10, y: 11.95),
                controlPoint2: NSPoint(x: 3.64, y: 11.18)
            )
            left.close()
            left.fill()

            // Center diagonal ribbon fold
            let center = NSBezierPath()
            center.move(to: NSPoint(x: 6.32, y: 8.65))
            center.curve(
                to: NSPoint(x: 7.38, y: 10.22),
                controlPoint1: NSPoint(x: 6.64, y: 9.55),
                controlPoint2: NSPoint(x: 6.96, y: 10.05)
            )
            center.line(to: NSPoint(x: 9.68, y: 7.35))
            center.curve(
                to: NSPoint(x: 8.62, y: 5.78),
                controlPoint1: NSPoint(x: 9.36, y: 6.45),
                controlPoint2: NSPoint(x: 9.04, y: 5.95)
            )
            center.close()
            center.fill()

            // Right front rising ribbon + rounded bottom fold (180° symmetric)
            let right = NSBezierPath()
            right.move(to: NSPoint(x: 14.90, y: 14.10))
            right.line(to: NSPoint(x: 12.35, y: 14.10))
            right.line(to: NSPoint(x: 10.18, y: 7.00))
            right.curve(
                to: NSPoint(x: 9.14, y: 5.72),
                controlPoint1: NSPoint(x: 9.98, y: 6.34),
                controlPoint2: NSPoint(x: 9.64, y: 5.88)
            )
            right.curve(
                to: NSPoint(x: 11.02, y: 4.05),
                controlPoint1: NSPoint(x: 9.44, y: 4.58),
                controlPoint2: NSPoint(x: 10.16, y: 4.05)
            )
            right.curve(
                to: NSPoint(x: 12.60, y: 6.50),
                controlPoint1: NSPoint(x: 11.90, y: 4.05),
                controlPoint2: NSPoint(x: 12.36, y: 4.82)
            )
            right.close()
            right.fill()

            return true
        }
        img.isTemplate = true
        return img
    }
}

@main
struct NasdaqTickerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var settings = AppContainer.shared.settings
    @ObservedObject private var viewModel = AppContainer.shared.viewModel

    var body: some Scene {
        MenuBarExtra {
            Text("\(viewModel.connectionStatus.displayText) • \(viewModel.marketStatus.detailText)")

            if let bannerError = viewModel.bannerError, !bannerError.isEmpty {
                Text(bannerError)
            }

            Divider()

            Button(settings.isScrollPaused ? "Bandı Devam Ettir" : "Bandı Duraklat") {
                settings.isScrollPaused.toggle()
            }

            Toggle("Konumu Düzenle", isOn: $settings.isEditingPosition)
            Toggle("Hisseye Tıklayınca Chrome'da Aç", isOn: $settings.openStockOnClick)

            Menu("Konum") {
                Button("Ekranın Üstü") {
                    settings.isEditingPosition = false
                    settings.position = .top
                }
                Button("Ekranın Altı") {
                    settings.isEditingPosition = false
                    settings.position = .bottom
                }
            }

            Divider()

            Button("Ayarlar…") {
                AppContainer.shared.windowCoordinator.showSettings()
            }
            .keyboardShortcut(",", modifiers: .command)

            Divider()

            Button("Çıkış") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            HStack(spacing: 3) {
                Image(nsImage: NasdaqMenuBarIcon.image())
                Image(nsImage: StatusDotImage.image(for: viewModel.connectionStatus.tone))
            }
        }

        Settings {
            SettingsView(settings: settings, viewModel: viewModel)
        }
    }
}
