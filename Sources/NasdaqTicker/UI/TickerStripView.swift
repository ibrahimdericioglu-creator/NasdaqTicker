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

public struct TickerStripView: View {
    @ObservedObject public var viewModel: TickerViewModel
    @ObservedObject public var settings: AppSettings

    @StateObject private var clock = MarqueeClock()
    @State private var cycleWidth: CGFloat = 0

    public init(viewModel: TickerViewModel, settings: AppSettings) {
        self.viewModel = viewModel
        self.settings = settings
    }

    public var body: some View {
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow, state: .active)
            Color.black.opacity(settings.backgroundOpacity * 0.55)

            HStack(spacing: 0) {
                LeadingStatusArea(
                    connectionStatus: viewModel.connectionStatus,
                    marketStatus: viewModel.marketStatus,
                    bannerError: viewModel.bannerError,
                    isEditingPosition: settings.isEditingPosition,
                    fontSize: settings.fontSize
                )

                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 1)
                    .padding(.vertical, 5)

                GeometryReader { geo in
                    TimelineView(.animation(paused: settings.isScrollPaused)) { context in
                        let currentOffset = clock.currentOffset(
                            at: context.date,
                            speed: settings.scrollSpeed,
                            paused: settings.isScrollPaused,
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
                    .onPreferenceChange(StripWidthPreferenceKey.self) { measuredWidth in
                        if measuredWidth > 1 && abs(measuredWidth - cycleWidth) > 0.5 {
                            cycleWidth = measuredWidth
                        }
                    }
                }
            }

            if settings.isEditingPosition {
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .foregroundColor(.orange)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: CGFloat(settings.barHeight))
        .onChange(of: settings.isScrollPaused) { _ in
            clock.resetTimestamp()
        }
    }

    private var tickerSequenceRow: some View {
        HStack(spacing: 0) {
            ForEach(viewModel.displayedQuotes) { quote in
                TickerItemView(
                    quote: quote,
                    fontSize: settings.fontSize,
                    isQQQ: settings.showQQQ && quote.symbol == DefaultNasdaq100.qqq.symbol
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

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .shadow(color: dotColor.opacity(0.8), radius: 3)

            Text(marketStatus.badgeText)
                .font(.system(size: max(9, fontSize - 2.5), weight: .bold, design: .monospaced))
                .foregroundColor(marketStatus.isOpen ? Color(red: 0.30, green: 0.92, blue: 0.52) : Color.white.opacity(0.75))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(marketStatus.isOpen ? Color.green.opacity(0.20) : Color.white.opacity(0.10))
                )

            if isEditingPosition {
                Text("SÜRÜKLEYİN")
                    .font(.system(size: max(9, fontSize - 2.5), weight: .bold, design: .monospaced))
                    .foregroundColor(.orange)
            } else if let bannerError, !bannerError.isEmpty {
                Text(bannerError)
                    .font(.system(size: max(10, fontSize - 2), weight: .medium, design: .monospaced))
                    .foregroundColor(Color(red: 1.0, green: 0.72, blue: 0.38))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var dotColor: Color {
        switch connectionStatus.tone {
        case .green:
            return Color(red: 0.24, green: 0.88, blue: 0.48)
        case .yellow:
            return Color(red: 0.98, green: 0.78, blue: 0.22)
        case .red:
            return Color(red: 0.98, green: 0.34, blue: 0.34)
        case .gray:
            return Color.gray
        }
    }
}

private struct TickerItemView: View {
    let quote: StockQuote
    let fontSize: Double
    let isQQQ: Bool

    @State private var flashOpacity: Double = 0.0
    @State private var flashColor: Color = .clear

    var body: some View {
        HStack(spacing: 6) {
            Text(quote.symbol)
                .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                .foregroundColor(isQQQ ? Color(red: 0.56, green: 0.84, blue: 1.0) : .white)

            Text(formattedPrice)
                .font(.system(size: fontSize, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(Color.white.opacity(0.92))

            Text(formattedPercent)
                .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(changeColor)

            Text("•")
                .font(.system(size: max(9, fontSize - 2), weight: .regular, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.24))
                .padding(.leading, 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(flashColor.opacity(flashOpacity))
        )
        .onChange(of: quote.lastFlashDate) { _ in
            guard let dir = quote.lastFlashDirection else { return }
            flashColor = (dir == .up) ? Color.green : Color.red
            flashOpacity = 0.42
            withAnimation(.easeOut(duration: 0.75)) {
                flashOpacity = 0.0
            }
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
            return Color.white.opacity(0.45)
        }
        if pct >= 0.005 {
            return Color(red: 0.28, green: 0.90, blue: 0.50)
        } else if pct <= -0.005 {
            return Color(red: 0.98, green: 0.36, blue: 0.36)
        } else {
            return Color.white.opacity(0.60)
        }
    }
}
