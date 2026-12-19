import Foundation

public final class SymbolStore: @unchecked Sendable {
    public let directoryURL: URL
    public let fileURL: URL

    private let fileManager: FileManager
    private let queue = DispatchQueue(label: "com.local.nasdaqticker.symbolstore")

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        self.directoryURL = appSupport.appendingPathComponent("NasdaqTicker", isDirectory: true)
        self.fileURL = directoryURL.appendingPathComponent("nasdaq100.json", isDirectory: false)
    }

    public func load() -> [StockConstituent] {
        queue.sync {
            ensureDirectoryExists()
            if !fileManager.fileExists(atPath: fileURL.path) {
                seedInitialFile()
            }

            if let data = try? Data(contentsOf: fileURL),
               let decoded = try? JSONDecoder().decode([StockConstituent].self, from: data),
               !decoded.isEmpty {
                return deduplicated(decoded)
            }

            return DefaultNasdaq100.constituents
        }
    }

    public func save(_ constituents: [StockConstituent]) {
        let cleaned = deduplicated(constituents)
        queue.sync {
            ensureDirectoryExists()
            writeConstituents(cleaned)
        }
    }

    public func resetToDefault() -> [StockConstituent] {
        queue.sync {
            ensureDirectoryExists()
            if let bundledURL = Bundle.main.url(forResource: "nasdaq100", withExtension: "json"),
               let data = try? Data(contentsOf: bundledURL),
               let decoded = try? JSONDecoder().decode([StockConstituent].self, from: data),
               !decoded.isEmpty {
                try? data.write(to: fileURL, options: [.atomic])
                return deduplicated(decoded)
            }

            let defaults = DefaultNasdaq100.constituents
            writeConstituents(defaults)
            return defaults
        }
    }

    private func ensureDirectoryExists() {
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    private func seedInitialFile() {
        if let bundledURL = Bundle.main.url(forResource: "nasdaq100", withExtension: "json") {
            do {
                try fileManager.copyItem(at: bundledURL, to: fileURL)
                return
            } catch {
                // Bundled copy failed; fall back to writing embedded defaults
            }
        }
        writeConstituents(DefaultNasdaq100.constituents)
    }

    private func writeConstituents(_ items: [StockConstituent]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(items) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    private func deduplicated(_ items: [StockConstituent]) -> [StockConstituent] {
        var seen = Set<String>()
        var result: [StockConstituent] = []
        result.reserveCapacity(items.count)
        for item in items {
            let sym = item.symbol.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sym.isEmpty, !seen.contains(sym) else { continue }
            seen.insert(sym)
            result.append(StockConstituent(symbol: sym, name: item.name, weight: item.weight))
        }
        return result
    }
}
