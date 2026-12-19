import AppKit
import SwiftUI

public struct SettingsView: View {
    @ObservedObject public var settings: AppSettings
    @ObservedObject public var viewModel: TickerViewModel

    @State private var apiKeyInput: String = ""
    @State private var revealAPIKey: Bool = false
    @State private var apiStatusMessage: String? = nil
    @State private var apiStatusIsError: Bool = false
    @State private var isTestingKey: Bool = false
    @State private var loginItemError: String? = nil

    @State private var newSymbolText: String = ""
    @State private var symbolFeedback: String? = nil
    @State private var searchQuery: String = ""
    @State private var availableScreens: [ScreenInfo] = AppSettings.availableScreens()

    public init(settings: AppSettings, viewModel: TickerViewModel) {
        self.settings = settings
        self.viewModel = viewModel
    }

    public var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("Genel", systemImage: "key.fill")
                }

            appearanceTab
                .tabItem {
                    Label("Görünüm", systemImage: "slider.horizontal.3")
                }

            symbolsTab
                .tabItem {
                    Label("Hisseler", systemImage: "list.bullet.rectangle")
                }
        }
        .padding(18)
        .frame(width: 580, height: 470)
        .onAppear {
            availableScreens = AppSettings.availableScreens()
            settings.refreshLaunchAtLoginStatus()
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            if !viewModel.hasAPIKey || isInvalidKeyError {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(isInvalidKeyError ? "Finnhub API Anahtarı Geçersiz" : "Finnhub API Anahtarı Gerekli")
                                .font(.headline)
                            Text("Canlı veri akışını başlatmak için ücretsiz Finnhub API anahtarınızı aşağıya girip kaydedin. Anahtar macOS Anahtar Zinciri'nde güvenle saklanır.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Finnhub API Anahtarı") {
                HStack(spacing: 8) {
                    if revealAPIKey {
                        TextField(
                            viewModel.hasAPIKey ? "Yeni anahtar girin (mevcut Keychain'de)" : "Finnhub API anahtarını yapıştırın",
                            text: $apiKeyInput
                        )
                        .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField(
                            viewModel.hasAPIKey ? "Yeni anahtar girin (mevcut Keychain'de)" : "Finnhub API anahtarını yapıştırın",
                            text: $apiKeyInput
                        )
                        .textFieldStyle(.roundedBorder)
                    }

                    Button {
                        revealAPIKey.toggle()
                    } label: {
                        Image(systemName: revealAPIKey ? "eye.slash" : "eye")
                    }
                    .help(revealAPIKey ? "Gizle" : "Göster")
                }

                HStack(spacing: 10) {
                    Button("Kaydet ve Bağlan") {
                        saveKeyAction()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button(isTestingKey ? "Test Ediliyor…" : "Anahtarı Test Et") {
                        testKeyAction()
                    }
                    .disabled(isTestingKey || (apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !viewModel.hasAPIKey))

                    Spacer()

                    if viewModel.hasAPIKey {
                        Button("Anahtarı Sil", role: .destructive) {
                            deleteKeyAction()
                        }
                    }
                }

                if let apiStatusMessage {
                    Text(apiStatusMessage)
                        .font(.caption)
                        .foregroundColor(apiStatusIsError ? .red : .green)
                }

                HStack {
                    if let registerURL = URL(string: "https://finnhub.io/register") {
                        Link("Ücretsiz Finnhub API Anahtarı Al (finnhub.io)", destination: registerURL)
                            .font(.caption)
                    }
                    Spacer()
                    Text(viewModel.hasAPIKey ? "Durum: Keychain'de kayıtlı" : "Durum: Kayıtlı anahtar yok")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Section("Sistem ve Durum") {
                Toggle(
                    "Mac açılışında otomatik başlat",
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { newValue in
                            loginItemError = settings.setLaunchAtLogin(newValue)
                        }
                    )
                )

                if let loginItemError {
                    Text(loginItemError)
                        .font(.caption)
                        .foregroundColor(.red)
                }

                LabeledContent("Bağlantı") {
                    Text(viewModel.connectionStatus.displayText)
                        .foregroundColor(statusColor)
                }
                LabeledContent("Piyasa") {
                    Text(viewModel.marketStatus.detailText)
                }
                LabeledContent("Hibrit Dağılım") {
                    Text("WebSocket: \(viewModel.wsSymbolCount) hisse (maks 50) • REST: \(viewModel.restSymbolCount) hisse")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let lastUpdatedAt = viewModel.lastUpdatedAt {
                    LabeledContent("Son Güncelleme") {
                        Text(lastUpdatedAt, style: .time)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section("Finnhub Ücretsiz Plan Bilgisi") {
                Text("Yalnızca kişisel kullanım içindir. REST limiti: 60 istek/dk (uygulama pay bırakarak en fazla 55 istek/dk kullanır) ve 30 istek/sn. WebSocket aynı anda en fazla 50 sembol destekler.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Appearance Tab

    private var appearanceTab: some View {
        Form {
            Section("Konum ve Ekran") {
                Picker("Konum", selection: $settings.position) {
                    ForEach(TickerPosition.allCases) { pos in
                        Text(pos.title).tag(pos)
                    }
                }

                Toggle("Konumu Sürükleyerek Düzenle", isOn: $settings.isEditingPosition)
                if settings.isEditingPosition {
                    Text("Bandı fare ile yukarı veya aşağı sürükleyebilirsiniz. İşiniz bitince kilitlemek için bu seçeneği kapatın.")
                        .font(.caption)
                        .foregroundColor(.orange)
                }

                HStack {
                    Picker("Ekran", selection: $settings.selectedScreenID) {
                        ForEach(availableScreens) { screen in
                            Text(screen.name).tag(screen.id)
                        }
                    }
                    Button {
                        availableScreens = AppSettings.availableScreens()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Ekran listesini yenile")
                }
            }

            Section("Bant Görünümü") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Kaydırma Hızı")
                        Spacer()
                        Text("\(Int(settings.scrollSpeed)) px/sn")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $settings.scrollSpeed, in: 20...180, step: 5)
                }

                Toggle("Kaydırmayı Duraklat", isOn: $settings.isScrollPaused)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Bant Yüksekliği")
                        Spacer()
                        Text("\(Int(settings.barHeight)) px")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $settings.barHeight, in: 26...44, step: 1)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Arka Plan Opaklığı")
                        Spacer()
                        Text("\(Int(settings.backgroundOpacity * 100))%")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $settings.backgroundOpacity, in: 0.30...1.00, step: 0.05)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Yazı Boyutu")
                        Spacer()
                        Text("\(Int(settings.fontSize)) pt")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $settings.fontSize, in: 10...18, step: 1)
                }
            }

            Section("Tıklama ve Tarayıcı") {
                Toggle("Hisseye tıklayınca Chrome'da aç", isOn: $settings.openStockOnClick)

                if settings.openStockOnClick {
                    Picker("Açılacak Site", selection: $settings.quoteWebSite) {
                        ForEach(QuoteWebSite.allCases) { site in
                            Text(site.title).tag(site)
                        }
                    }
                    Text("Fare bandın üzerindeyken kaydırma otomatik duraklar; hisseye veya NDX 100 rozetine tıklayınca Google Chrome'da açılır. Chrome yüklü değilse varsayılan tarayıcı kullanılır.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text("Tıklama geçirme modu aktif: bandın üzerindeki tıklamalar arkadaki pencerelere geçer.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Section("Sıralama ve Endeks") {
                Picker("Hisse Sırası", selection: $settings.sortOrder) {
                    ForEach(TickerSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }

                Toggle("Bandın başında QQQ ETF'si göster (WS kotasından 1 slot kullanır)", isOn: $settings.showQQQ)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Symbols Tab

    private var symbolsTab: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                TextField("Hisse ekle (örn: ARM, PLTR)", text: $newSymbolText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        addSymbolAction()
                    }
                Button("Ekle") {
                    addSymbolAction()
                }
                .disabled(newSymbolText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                TextField("Ara…", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
            }

            if let symbolFeedback {
                HStack {
                    Text(symbolFeedback)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
            }

            List {
                ForEach(filteredConstituents) { item in
                    let isWS = viewModel.isWebSocketSymbol(item.symbol)
                    HStack(spacing: 10) {
                        Text("#\(rankOf(item.symbol))")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                            .frame(width: 34, alignment: .leading)

                        Text(item.symbol)
                            .font(.system(.body, design: .monospaced).bold())
                            .frame(width: 64, alignment: .leading)

                        Text(item.name)
                            .lineLimit(1)
                            .foregroundColor(.secondary)

                        Spacer()

                        Text(String(format: "%.2f%%", item.weight))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)

                        Text(isWS ? "WS" : "REST")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(isWS ? Color.green.opacity(0.2) : Color.secondary.opacity(0.18))
                            )
                            .foregroundColor(isWS ? .green : .secondary)

                        Button {
                            viewModel.removeSymbol(item.symbol)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                        .help("\(item.symbol) hissesini kaldır")
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(.inset)

            HStack {
                Text("Toplam: \(viewModel.constituents.count) hisse (İlk 50 anlık WebSocket, kalanlar REST)")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Spacer()

                Button("JSON'u Finder'da Aç") {
                    NSWorkspace.shared.activateFileViewerSelecting([viewModel.symbolsFileURL])
                }

                Button("JSON'dan Yenile") {
                    viewModel.reloadSymbolsFromDisk()
                    symbolFeedback = "Liste diskten yeniden yüklendi."
                }

                Button("Varsayılana Sıfırla") {
                    viewModel.resetSymbolsToDefault()
                    symbolFeedback = "Varsayılan NASDAQ-100 listesi geri yüklendi."
                }
            }
        }
    }

    // MARK: - Helpers

    private var isInvalidKeyError: Bool {
        if case .error(let msg) = viewModel.connectionStatus {
            return msg.lowercased().contains("anahtar")
        }
        return false
    }

    private var statusColor: Color {
        switch viewModel.connectionStatus.tone {
        case .green: return .green
        case .yellow: return .orange
        case .red: return .red
        case .gray: return .secondary
        }
    }

    private var filteredConstituents: [StockConstituent] {
        let sorted = viewModel.constituents.sorted { lhs, rhs in
            if lhs.weight != rhs.weight { return lhs.weight > rhs.weight }
            return lhs.symbol < rhs.symbol
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sorted }
        return sorted.filter {
            $0.symbol.lowercased().contains(q) || $0.name.lowercased().contains(q)
        }
    }

    private func rankOf(_ symbol: String) -> Int {
        let sorted = viewModel.constituents.sorted { lhs, rhs in
            if lhs.weight != rhs.weight { return lhs.weight > rhs.weight }
            return lhs.symbol < rhs.symbol
        }
        return (sorted.firstIndex(where: { $0.symbol == symbol }) ?? 0) + 1
    }

    private func saveKeyAction() {
        do {
            try viewModel.saveAPIKey(apiKeyInput)
            apiKeyInput = ""
            apiStatusIsError = false
            apiStatusMessage = "API anahtarı Keychain'e kaydedildi ve bağlantı başlatıldı."
        } catch {
            apiStatusIsError = true
            apiStatusMessage = error.localizedDescription
        }
    }

    private func testKeyAction() {
        isTestingKey = true
        apiStatusMessage = nil
        let candidate = apiKeyInput

        Task {
            let result = await viewModel.testAPIKey(candidate)
            await MainActor.run {
                isTestingKey = false
                switch result {
                case .success:
                    apiStatusIsError = false
                    apiStatusMessage = "Bağlantı başarılı! Finnhub API anahtarı geçerli."
                case .failure(let err):
                    apiStatusIsError = true
                    apiStatusMessage = err.localizedDescription
                }
            }
        }
    }

    private func deleteKeyAction() {
        do {
            try viewModel.deleteAPIKey()
            apiKeyInput = ""
            apiStatusIsError = false
            apiStatusMessage = "API anahtarı Keychain'den silindi."
        } catch {
            apiStatusIsError = true
            apiStatusMessage = error.localizedDescription
        }
    }

    private func addSymbolAction() {
        let raw = newSymbolText
        if viewModel.addSymbol(raw) {
            symbolFeedback = "\(raw.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)) listeye eklendi."
            newSymbolText = ""
        } else {
            symbolFeedback = "Geçersiz veya zaten listede bulunan sembol."
        }
    }
}
