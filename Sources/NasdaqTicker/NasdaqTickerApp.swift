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
                Image(systemName: "chart.line.uptrend.xyaxis")
                Image(nsImage: StatusDotImage.image(for: viewModel.connectionStatus.tone))
            }
        }

        Settings {
            SettingsView(settings: settings, viewModel: viewModel)
        }
    }
}
