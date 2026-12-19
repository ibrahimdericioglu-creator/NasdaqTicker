import AppKit
import Foundation

/// Opens a stock's quote page in Google Chrome; falls back to the default browser
/// when Chrome is not installed or fails to open the URL.
public enum QuoteWebOpener {
    public static let chromeBundleIdentifiers = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.canary"
    ]

    public static func open(symbol: String, site: QuoteWebSite) {
        guard let url = site.url(for: symbol) else { return }
        open(url: url)
    }

    public static func openIndex(site: QuoteWebSite) {
        guard let url = site.indexURL else { return }
        open(url: url)
    }

    public static func open(url: URL) {
        let workspace = NSWorkspace.shared

        guard let chromeURL = chromeBundleIdentifiers
            .lazy
            .compactMap({ workspace.urlForApplication(withBundleIdentifier: $0) })
            .first else {
            workspace.open(url)
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        workspace.open([url], withApplicationAt: chromeURL, configuration: configuration) { _, error in
            if error != nil {
                DispatchQueue.main.async {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}
