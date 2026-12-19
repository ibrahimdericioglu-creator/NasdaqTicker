import SwiftUI

private struct StripWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}

private final class MarqueeClock: ObservableObject {
    var offset: CGFloat = 0
    var lastTimestamp: Date?

    func currentOffset(
        at timestamp: Date,
        speed: Double,
        paused: Bool,
        cycleWidth: CGFloat
    ) -> CGFloat {
        guard cycleWidth > 1 else {
            lastTimestamp = nil
            offset = 0
            return 0
        }

        if paused {
            lastTimestamp = nil
            offset = offset.truncatingRemainder(dividingBy: cycleWidth)
            return offset
        }

        guard let previous = lastTimestamp else {
            lastTimestamp = timestamp
            return offset
        }

        let dt = min(max(timestamp.timeIntervalSince(previous), 0), 0.1)
        lastTimestamp = timestamp
        offset += CGFloat(dt * speed)
        if offset >= cycleWidth {
            offset = offset.truncatingRemainder(dividingBy: cycleWidth)
        }
        return offset
    }

    func resetTimestamp() {
        lastTimestamp = nil
    }
}

private enum BloombergPalette {
    static let obsidianTop = Color(red: 0.055, green: 0.065, blue: 0.085)
    static let obsidianBottom = Color(red: 0.015, green: 0.020, blue: 0.028)
    static let anchorSurface = Color(red: 0.075, green: 0.090, blue: 0.115)
    static let amber = Color(red: 1.00, green: 0.58, blue: 0.00)
    static let amberText = Color(red: 1.00, green: 0.67, blue: 0.16)
    static let nasdaqCyan = Color(red: 0.00, green: 0.76, blue: 1.00)
    static let priceWhite = Color(red: 0.96, green: 0.97, blue: 0.99)
    static let upGreen = Color(red: 0.00, green: 0.89, blue: 0.45)
    static let downRed = Color(red: 1.00, green: 0.27, blue: 0.24)
    static let neutralGray = Color(red: 0.58, green: 0.63, blue: 0.70)
    static let hairline = Color.white.opacity(0.14)
}

public struct TickerStripView: View {
    @ObservedObject public var viewModel: TickerViewModel
    @ObservedObject public var settings: AppSettings

    @StateObject private var clock = MarqueeClock()
    @State private var cycleWidth: CGFloat = 0

    public init(viewModel: TickerViewModel, settings: AppSettings) {
        self.viewModel = viewModel
        self.settings = settings
    }

    private var isEffectivelyPaused: Bool {
        settings.isScrollPaused
            || (settings.openStockOnClick && !settings.isEditingPosition && settings.isPointerOverStrip)
    }

    private var areItemsClickable: Bool {
        settings.openStockOnClick && !settings.isEditingPosition
    }

    public var body: some View {
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow, state: .active)
            LinearGradient(
                colors: [
                    BloombergPalette.obsidianTop.opacity(min(1.0, settings.backgroundOpacity * 0.94)),
                    BloombergPalette.obsidianBottom.opacity(min(1.0, settings.backgroundOpacity * 0.98))
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(spacing: 0) {
                LeadingStatusArea(
                    connectionStatus: viewModel.connectionStatus,
                    marketStatus: viewModel.marketStatus,
                    bannerError: viewModel.bannerError,
                    isEditingPosition: settings.isEditingPosition,
                    fontSize: settings.fontSize,
                    backgroundOpacity: settings.backgroundOpacity,
                    isClickable: areItemsClickable,
                    onSelectIndex: {
                        QuoteWebOpener.openIndex(site: settings.quoteWebSite)
                    }
                )

                GeometryReader { geo in
                    TimelineView(.animation(paused: isEffectivelyPaused)) { context in
                        let currentOffset = clock.currentOffset(
                            at: context.date,
                            speed: settings.scrollSpeed,
                            paused: isEffectivelyPaused,
                            cycleWidth: cycleWidth
                        )
                        let repeatCount = cycleWidth > 1
                            ? max(2, Int(ceil(geo.size.width / cycleWidth)) + 1)
                            : 2

                        HStack(spacing: 0) {
                            ForEach(0..<repeatCount, id: \.self) { index in
                                tickerSequenceRow
                                    .background(
                                        Group {
                                            if index == 0 {
                                                GeometryReader { contentGeo in
                                                    Color.clear.preference(
                                                        key: StripWidthPreferenceKey.self,
                                                        value: contentGeo.size.width
                                                    )
                                                }
                                            }
                                        }
                                    )
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .offset(x: -currentOffset)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                    .clipped()
                    .mask(
                        HStack(spacing: 0) {
                            LinearGradient(
                                colors: [.clear, .black],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 12)

                            Rectangle().fill(Color.black)

                            LinearGradient(
                                colors: [.black, .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 16)
                        }
                    )
                    .onPreferenceChange(StripWidthPreferenceKey.self) { measuredWidth in
                        if measuredWidth > 1 && abs(measuredWidth - cycleWidth) > 0.5 {
                            cycleWidth = measuredWidth
                        }
                    }
                }
            }

            if settings.isEditingPosition {
                Rectangle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .foregroundColor(BloombergPalette.amber)
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(BloombergPalette.amber.opacity(0.88))
                .frame(height: 1.5)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(height: 1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: CGFloat(settings.barHeight))
        .onChange(of: isEffectivelyPaused) { _ in
            clock.resetTimestamp()
        }
    }

    private var tickerSequenceRow: some View {
        HStack(spacing: 0) {
            ForEach(viewModel.displayedQuotes) { quote in
                TickerItemView(
                    quote: quote,
                    fontSize: settings.fontSize,
                    isQQQ: settings.showQQQ && quote.symbol == DefaultNasdaq100.qqq.symbol,
                    isClickable: areItemsClickable,
                    onSelect: {
                        QuoteWebOpener.open(symbol: quote.symbol, site: settings.quoteWebSite)
                    }
                )
            }
        }
    }
}

private struct LeadingStatusArea: View {
    let connectionStatus: ConnectionStatus
    let marketStatus: MarketSessionState
    let bannerError: String?
    let isEditingPosition: Bool
    let fontSize: Double
    let backgroundOpacity: Double
    let isClickable: Bool
    let onSelectIndex: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Text("NDX 100")
                .font(.system(size: max(9, fontSize - 2), weight: .black, design: .monospaced))
                .tracking(0.5)
                .foregroundColor(.black)
                .padding(.horizontal, 9)
                .frame(maxHeight: .infinity)
                .background(BloombergPalette.amber)
                .contentShape(Rectangle())
                .onTapGesture {
                    if isClickable {
                        onSelectIndex()
                    }
                }

            HStack(spacing: 7) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                    .shadow(color: dotColor.opacity(0.85), radius: 3)

                Text(marketStatus.badgeText)
                    .font(.system(size: max(9, fontSize - 2.5), weight: .bold, design: .monospaced))
                    .foregroundColor(marketStatus.isOpen ? BloombergPalette.upGreen : BloombergPalette.neutralGray)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 2)
                            .fill(marketStatus.isOpen ? BloombergPalette.upGreen.opacity(0.14) : Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 2)
                            .strokeBorder(
                                marketStatus.isOpen ? BloombergPalette.upGreen.opacity(0.55) : Color.white.opacity(0.18),
                                lineWidth: 0.75
                            )
                    )

                if isEditingPosition {
                    Text("SÜRÜKLE")
                        .font(.system(size: max(9, fontSize - 2.5), weight: .bold, design: .monospaced))
                        .foregroundColor(BloombergPalette.amber)
                } else if let bannerError, !bannerError.isEmpty {
                    Text(bannerError)
                        .font(.system(size: max(10, fontSize - 2), weight: .medium, design: .monospaced))
                        .foregroundColor(BloombergPalette.amberText)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .frame(maxHeight: .infinity)
            .background(BloombergPalette.anchorSurface.opacity(min(1.0, backgroundOpacity * 0.95)))

            Rectangle()
                .fill(BloombergPalette.amber.opacity(0.55))
                .frame(width: 1)
                .frame(maxHeight: .infinity)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var dotColor: Color {
        switch connectionStatus.tone {
        case .green:
            return BloombergPalette.upGreen
        case .yellow:
            return BloombergPalette.amber
        case .red:
            return BloombergPalette.downRed
        case .gray:
            return BloombergPalette.neutralGray
        }
    }
}

private struct TickerItemView: View {
    let quote: StockQuote
    let fontSize: Double
    let isQQQ: Bool
    let isClickable: Bool
    let onSelect: () -> Void

    @State private var flashOpacity: Double = 0.0
    @State private var flashColor: Color = .clear
    @State private var isHovered: Bool = false
    @State private var tapFlashOpacity: Double = 0.0

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                symbolView

                Text(formattedPrice)
                    .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(BloombergPalette.priceWhite)

                Text(formattedPercent)
                    .font(.system(size: max(9.5, fontSize - 0.5), weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(changeColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 2)
                            .fill(deltaBackgroundColor)
                    )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .frame(maxHeight: .infinity)
            .background(
                ZStack {
                    Rectangle()
                        .fill(flashColor.opacity(flashOpacity))
                    Rectangle()
                        .fill(BloombergPalette.amber.opacity(isHovered && isClickable ? 0.12 : 0.0))
                    Rectangle()
                        .fill(Color.white.opacity(tapFlashOpacity))
                }
            )
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovered = hovering
            }
            .onTapGesture {
                guard isClickable else { return }
                tapFlashOpacity = 0.28
                withAnimation(.easeOut(duration: 0.35)) {
                    tapFlashOpacity = 0.0
                }
                onSelect()
            }

            Rectangle()
                .fill(BloombergPalette.hairline)
                .frame(width: 1, height: max(12, CGFloat(fontSize) + 2))
        }
        .onChange(of: quote.lastFlashDate) { _ in
            guard let dir = quote.lastFlashDirection else { return }
            flashColor = (dir == .up) ? BloombergPalette.upGreen : BloombergPalette.downRed
            flashOpacity = (dir == .up) ? 0.34 : 0.36
            withAnimation(.easeOut(duration: 0.70)) {
                flashOpacity = 0.0
            }
        }
    }

    @ViewBuilder
    private var symbolView: some View {
        if isQQQ {
            Text(quote.symbol)
                .font(.system(size: fontSize, weight: .black, design: .monospaced))
                .foregroundColor(BloombergPalette.nasdaqCyan)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 2)
                        .fill(BloombergPalette.nasdaqCyan.opacity(0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(BloombergPalette.nasdaqCyan.opacity(0.45), lineWidth: 0.75)
                )
        } else {
            Text(quote.symbol)
                .font(.system(size: fontSize, weight: .heavy, design: .monospaced))
                .foregroundColor(BloombergPalette.amberText)
        }
    }

    private var formattedPrice: String {
        guard let price = quote.price, price > 0 else {
            return "--"
        }
        return String(format: "%.2f", price)
    }

    private var formattedPercent: String {
        guard let pct = quote.percentChange else {
            return "--"
        }
        if pct >= 0.005 {
            return String(format: "▲ +%.2f%%", pct)
        } else if pct <= -0.005 {
            return String(format: "▼ %.2f%%", pct)
        } else {
            return "• 0.00%"
        }
    }

    private var changeColor: Color {
        guard let pct = quote.percentChange else {
            return BloombergPalette.neutralGray.opacity(0.65)
        }
        if pct >= 0.005 {
            return BloombergPalette.upGreen
        } else if pct <= -0.005 {
            return BloombergPalette.downRed
        } else {
            return BloombergPalette.neutralGray
        }
    }

    private var deltaBackgroundColor: Color {
        guard let pct = quote.percentChange else {
            return .clear
        }
        if pct >= 0.005 {
            return BloombergPalette.upGreen.opacity(0.14)
        } else if pct <= -0.005 {
            return BloombergPalette.downRed.opacity(0.16)
        } else {
            return Color.white.opacity(0.06)
        }
    }
}
