import AppKit
import Combine
import SwiftUI

public final class TickerPanel: NSPanel {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isFloatingPanel = true
        self.isReleasedWhenClosed = false
        self.ignoresMouseEvents = true
        self.isMovableByWindowBackground = false
        self.becomesKeyOnlyIfNeeded = true
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }
}

public struct VisualEffectBackground: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode
    public let state: NSVisualEffectView.State

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.wantsLayer = true
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

private final class ClickableHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChanged: ((Bool) -> Void)?
    var shouldUsePointingHand: (() -> Bool)?
    private var hoverTrackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChanged?(true)
        if shouldUsePointingHand?() == true {
            NSCursor.pointingHand.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChanged?(false)
        NSCursor.arrow.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        if shouldUsePointingHand?() == true {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}

@MainActor
public final class TickerPanelController: NSObject, NSWindowDelegate {
    private let settings: AppSettings
    private let viewModel: TickerViewModel
    private var panel: TickerPanel?
    private var cancellables = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?
    private var isUpdatingFrameProgrammatically = false

    public init(settings: AppSettings, viewModel: TickerViewModel) {
        self.settings = settings
        self.viewModel = viewModel
        super.init()
        bindSettings()
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    public func showPanel() {
        if panel == nil {
            let initialFrame = calculateTargetFrame()
            let newPanel = TickerPanel(contentRect: initialFrame)
            newPanel.delegate = self

            let rootView = TickerStripView(viewModel: viewModel, settings: settings)
            let hostingView = ClickableHostingView(rootView: rootView)
            hostingView.autoresizingMask = [.width, .height]
            hostingView.frame = NSRect(origin: .zero, size: initialFrame.size)
            hostingView.onHoverChanged = { [weak self] hovering in
                Task { @MainActor [weak self] in
                    self?.settings.isPointerOverStrip = hovering
                }
            }
            hostingView.shouldUsePointingHand = { [weak self] in
                guard let self else { return false }
                return MainActor.assumeIsolated {
                    self.settings.openStockOnClick && !self.settings.isEditingPosition
                }
            }

            newPanel.contentView = hostingView
            self.panel = newPanel
        }

        updateMouseInteractionMode()
        updateFrame()
        panel?.orderFrontRegardless()
    }

    public func windowDidMove(_ notification: Notification) {
        guard !isUpdatingFrameProgrammatically,
              settings.isEditingPosition,
              let panel else {
            return
        }

        let screen = AppSettings.targetScreen(for: settings.selectedScreenID)
        let clampedY: CGFloat
        if let screen {
            let minY = screen.frame.minY
            let maxY = screen.frame.maxY - panel.frame.height
            clampedY = min(max(panel.frame.origin.y, minY), maxY)
        } else {
            clampedY = panel.frame.origin.y
        }

        settings.customOriginY = Double(clampedY)
        if settings.position != .custom {
            settings.position = .custom
        }
    }

    private func bindSettings() {
        settings.$position
            .dropFirst()
            .sink { [weak self] _ in
                self?.updateFrame()
            }
            .store(in: &cancellables)

        settings.$selectedScreenID
            .dropFirst()
            .sink { [weak self] _ in
                self?.updateFrame()
            }
            .store(in: &cancellables)

        settings.$barHeight
            .dropFirst()
            .sink { [weak self] _ in
                self?.updateFrame()
            }
            .store(in: &cancellables)

        settings.$isEditingPosition
            .dropFirst()
            .sink { [weak self] editing in
                self?.updateMouseInteractionMode()
                if !editing {
                    self?.updateFrame()
                }
            }
            .store(in: &cancellables)

        settings.$openStockOnClick
            .dropFirst()
            .sink { [weak self] _ in
                self?.updateMouseInteractionMode()
            }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateFrame()
            }
        }
    }

    private func updateMouseInteractionMode() {
        guard let panel else { return }
        let editing = settings.isEditingPosition
        let interactive = editing || settings.openStockOnClick
        panel.ignoresMouseEvents = !interactive
        panel.isMovableByWindowBackground = editing
        if !settings.openStockOnClick || editing {
            settings.isPointerOverStrip = false
        }
    }

    private func updateFrame() {
        guard let panel else { return }
        let targetFrame = calculateTargetFrame()
        isUpdatingFrameProgrammatically = true
        panel.setFrame(targetFrame, display: true)
        isUpdatingFrameProgrammatically = false
    }

    private func calculateTargetFrame() -> NSRect {
        guard let screen = AppSettings.targetScreen(for: settings.selectedScreenID) else {
            return NSRect(x: 0, y: 0, width: 1280, height: CGFloat(settings.barHeight))
        }

        let full = screen.frame
        let visible = screen.visibleFrame
        let height = CGFloat(settings.barHeight)
        let width = full.width
        let originX = full.origin.x
        let originY: CGFloat

        switch settings.position {
        case .top:
            originY = visible.maxY - height
        case .bottom:
            originY = visible.minY
        case .custom:
            let fallbackY = visible.maxY - height
            let savedY = settings.customOriginY.map { CGFloat($0) } ?? fallbackY
            let minY = full.minY
            let maxY = full.maxY - height
            originY = min(max(savedY, minY), maxY)
        }

        return NSRect(x: originX, y: originY, width: width, height: height)
    }
}
