import AppKit
import CoreGraphics
import SwiftUI
import LinkageCore

@main
struct LinkageMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // Pure Desktop Widget + Menu Bar item (no Dock clutter)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let defaultsKey = "linkage_native_settings_v1"

    private let engine = TimerEngine()
    private let sound = SoundEngine()
    private var panel: LinkagePanel!
    private var hostingView: LinkageHostingView<InstrumentView>?
    private var statusItem: NSStatusItem!
    private var menuPanel: MenuBarDropdownPanel?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?

    // Demand-driven dual-frequency loop: 120Hz while physically animating, 1Hz coalesced when calm/occluded!
    private var frameTimer: Timer?
    private var isHighRefreshRunning: Bool = false
    private var lastFrameUptime: Double = ProcessInfo.processInfo.systemUptime
    private var lastStatusTitle: String = ""
    private var isScreenAsleep: Bool = false

    private var dragOriginOnBegin: NSPoint = .zero
    private var dragMouseScreenOnBegin: NSPoint = .zero
    private var isDraggingWindow: Bool = false
    private var isContextMenuOpen: Bool = false

    private var drawerState = EdgeDrawerState()
    private var drawerGlobalMouseMonitor: Any?
    private var drawerLocalMouseMonitor: Any?
    private var drawerCheckTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadPersistedSettings()
        syncSoundPreferences()

        engine.onEffect = { [weak self] effect in
            self?.sound.handle(effect)
            if case .alarmComplete = effect {
                self?.handleAlarmRevealIfDocked()
            }
        }
        engine.onSettingsChanged = { [weak self] in
            self?.syncSoundPreferences()
            self?.savePersistedSettings()
            self?.updateStatusItemTitle()
        }
        engine.onWakeHighRefresh = { [weak self] in
            self?.ensureHighRefreshLoop()
        }

        setupDesktopPanel()
        setupMenuBarItem()
        setupVisibilityObservers()

        evaluatePanelVisibility()
        startCalmLoop()
        updateStatusItemTitle()
    }

    func applicationWillTerminate(_ notification: Notification) {
        closeMenuPanel()
        teardownDrawerMonitors()
        frameTimer?.invalidate()
        savePersistedSettings()
    }

    // MARK: - Panel Setup
    private func panelDimensions(for preset: WidgetSizePreset) -> NSSize {
        NSSize(width: preset.panelWidth, height: preset.panelHeight)
    }

    private func setupDesktopPanel() {
        let dim = panelDimensions(for: engine.sizePreset)
        let origin = initialWindowOrigin(size: dim)
        let rect = NSRect(origin: origin, size: dim)

        let p = LinkagePanel(engine: engine, contentRect: rect)
        p.onContextMenuAction = { [weak self] action in
            self?.handleContextMenuAction(action)
        }
        p.onContextMenuVisibilityChanged = { [weak self] visible in
            guard let self else { return }
            self.isContextMenuOpen = visible
            if !visible {
                self.evaluateDrawerPointer()
            }
        }

        let rootView = InstrumentView(
            engine: engine,
            onBeginWindowDrag: { [weak self] in
                guard let self else { return }
                self.isDraggingWindow = true
                self.drawerCheckTimer?.invalidate()
                self.drawerCheckTimer = nil
                let adjusted = self.drawerState.beginDrag(
                    panelOrigin: Self.edgePoint(self.panel.frame.origin),
                    preset: self.engine.sizePreset,
                    currentCollapseProgress: self.engine.drawerCollapseProgress
                )
                self.panel.setFrameOrigin(NSPoint(x: adjusted.x, y: adjusted.y))
                self.engine.dockedEdge = nil
                self.engine.drawerPreviewEdge = nil
                self.engine.snapDrawerCollapse(0.0)
                self.syncDrawerRuntimeState()
                self.dragOriginOnBegin = self.panel.frame.origin
                self.dragMouseScreenOnBegin = NSEvent.mouseLocation
                self.ensureHighRefreshLoop()
            },
            onMoveWindowDrag: { [weak self] in
                guard let self else { return }
                let cur = NSEvent.mouseLocation
                let rawOrigin = EdgePoint(
                    x: Double(self.dragOriginOnBegin.x + (cur.x - self.dragMouseScreenOnBegin.x)),
                    y: Double(self.dragOriginOnBegin.y + (cur.y - self.dragMouseScreenOnBegin.y))
                )
                let upd = self.drawerState.updateDrag(
                    panelOrigin: rawOrigin,
                    preset: self.engine.sizePreset,
                    screens: self.currentScreenBounds(),
                    enabled: self.engine.edgeDrawerEnabled
                )
                if abs(upd.clampedOrigin.x - rawOrigin.x) > 0.001 {
                    self.dragOriginOnBegin.x = CGFloat(upd.clampedOrigin.x)
                    self.dragMouseScreenOnBegin.x = cur.x
                }
                if abs(upd.clampedOrigin.y - rawOrigin.y) > 0.001 {
                    self.dragOriginOnBegin.y = CGFloat(upd.clampedOrigin.y)
                    self.dragMouseScreenOnBegin.y = cur.y
                }
                self.panel.setFrameOrigin(NSPoint(x: upd.clampedOrigin.x, y: upd.clampedOrigin.y))
                if self.engine.drawerPreviewEdge != upd.previewEdge {
                    self.engine.drawerPreviewEdge = upd.previewEdge
                }
                if upd.previewChanged && upd.previewEdge != nil {
                    self.sound.handle(.hapticAlignment)
                }
            },
            onEndWindowDrag: { [weak self] in
                guard let self else { return }
                self.isDraggingWindow = false
                self.engine.drawerPreviewEdge = nil
                let outcome = self.drawerState.endDrag(
                    panelOrigin: Self.edgePoint(self.panel.frame.origin),
                    mouseLocation: Self.edgePoint(NSEvent.mouseLocation),
                    preset: self.engine.sizePreset,
                    screens: self.currentScreenBounds(),
                    enabled: self.engine.edgeDrawerEnabled
                )
                switch outcome {
                case .floating(let clamped):
                    self.panel.setFrameOrigin(NSPoint(x: clamped.x, y: clamped.y))
                    self.engine.dockedEdge = nil
                    self.engine.setDrawerTargetCollapse(0.0)
                    self.syncDrawerRuntimeState()
                    self.sound.handle(.deskSettle)
                case .docked(let edge, let expandedOrigin, _):
                    let releaseOrigin = Self.edgePoint(self.panel.frame.origin)
                    let initialProgress = EdgeDrawerGeometry.initialCollapseProgress(
                        from: releaseOrigin,
                        expandedOrigin: expandedOrigin,
                        edge: edge,
                        preset: self.engine.sizePreset
                    )
                    self.panel.setFrameOrigin(NSPoint(x: expandedOrigin.x, y: expandedOrigin.y))
                    self.engine.dockedEdge = edge
                    self.engine.snapDrawerCollapse(initialProgress)
                    self.engine.setDrawerTargetCollapse(1.0)
                    if self.panel.isKeyWindow {
                        self.panel.resignKey()
                    }
                    self.syncDrawerRuntimeState()
                    self.sound.handle(.plungerInsert)
                    self.sound.handle(.hapticAlignment)
                }
                self.savePersistedSettings()
                self.evaluatePanelVisibility()
            },
            onFocusRequest: { [weak self] in
                guard let self else { return }
                self.panel.makeKey()
                self.engine.setRenderPaused(false, now: ProcessInfo.processInfo.systemUptime)
                self.ensureHighRefreshLoop()
            },
            onRevealDrawer: { [weak self] in
                self?.expandDockedDrawerImmediately()
            }
        )

        let hosting = LinkageHostingView(rootView: rootView)
        hosting.hitTestFilter = { [weak self] point, _ in
            guard let self else { return false }
            return EdgeDrawerGeometry.containsInteractivePoint(
                x: Double(point.x),
                y: Double(point.y),
                preset: self.engine.sizePreset,
                edge: self.engine.dockedEdge,
                collapseProgress: self.engine.drawerCollapseProgress,
                chassisOnly: false
            )
        }
        p.contentView = hosting
        p.orderFrontRegardless()
        self.hostingView = hosting
        self.panel = p
        restorePersistedDrawerIfNeeded()
        p.observeQuietLayer()
    }

    private func initialWindowOrigin(size: NSSize) -> NSPoint {
        if let saved = readPersistedSettings(),
           let x = saved.windowX, let y = saved.windowY {
            let origin = EdgePoint(x: x, y: y)
            let chassis = EdgeDrawerGeometry.chassisRect(panelOrigin: origin, preset: engine.sizePreset)
            if currentScreenBounds().contains(where: { $0.visibleFrame.intersects(chassis) }) {
                return NSPoint(x: x, y: y)
            }
        }
        return defaultTopRightOrigin(size: size)
    }

    private func defaultTopRightOrigin(size: NSSize) -> NSPoint {
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(
            x: vis.maxX - size.width,
            y: vis.maxY - size.height
        )
    }

    private func resizePanelKeepingCenter() {
        let oldFrame = panel.frame
        let oldChassisSize = Double(oldFrame.width) - WidgetSizePreset.horizontalPadding * 2.0
        let oldChassisCenterX = Double(oldFrame.midX)
        let oldChassisCenterY = Double(oldFrame.minY) + WidgetSizePreset.bottomPadding + oldChassisSize / 2.0

        let newSize = panelDimensions(for: engine.sizePreset)
        let centeredOrigin = EdgeDrawerGeometry.panelOrigin(
            forChassisOrigin: EdgePoint(
                x: oldChassisCenterX - engine.sizePreset.chassisSize / 2.0,
                y: oldChassisCenterY - engine.sizePreset.chassisSize / 2.0
            ),
            preset: engine.sizePreset
        )

        let targetOrigin: NSPoint
        if drawerState.dockedEdge != nil {
            let reanchored = drawerState.reanchor(
                currentPanelOrigin: centeredOrigin,
                preset: engine.sizePreset,
                screens: currentScreenBounds()
            )
            targetOrigin = NSPoint(x: reanchored.expandedOrigin.x, y: reanchored.expandedOrigin.y)
            if !reanchored.keptDocked {
                engine.dockedEdge = nil
                engine.snapDrawerCollapse(0.0)
                syncDrawerRuntimeState()
            }
        } else {
            targetOrigin = NSPoint(x: centeredOrigin.x, y: centeredOrigin.y)
        }

        panel.setFrame(NSRect(origin: targetOrigin, size: newSize), display: true, animate: true)
        savePersistedSettings()
        evaluatePanelVisibility()
    }

    private func centerPanelOnMainScreen() {
        undockDrawer()
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let sz = panel.frame.size
        let pt = NSPoint(x: vis.midX - sz.width / 2, y: vis.midY - sz.height / 2)
        panel.setFrameOrigin(pt)
        sound.handle(.deskSettle)
        savePersistedSettings()
        evaluatePanelVisibility()
    }

    private func handleContextMenuAction(_ action: String) {
        switch action {
        case "toggleLayer":
            engine.windowLayer = (engine.windowLayer == .desktop) ? .floating : .desktop
            panel.applyLayerMode(engine.windowLayer)
            savePersistedSettings()
            evaluatePanelVisibility()
        case "openPrefs":
            showPopover()
        case "undock":
            undockDrawer()
            sound.handle(.deskSettle)
            savePersistedSettings()
            evaluatePanelVisibility()
        case "center":
            centerPanelOnMainScreen()
        default:
            break
        }
    }

    private static func edgePoint(_ pt: NSPoint) -> EdgePoint {
        EdgePoint(x: Double(pt.x), y: Double(pt.y))
    }

    private static func edgeRect(_ rect: NSRect) -> EdgeRect {
        EdgeRect(minX: Double(rect.minX), minY: Double(rect.minY), width: Double(rect.width), height: Double(rect.height))
    }

    private func currentScreenBounds() -> [ScreenBounds] {
        NSScreen.screens.map {
            ScreenBounds(frame: Self.edgeRect($0.frame), visibleFrame: Self.edgeRect($0.visibleFrame))
        }
    }

    private func restorePersistedDrawerIfNeeded() {
        guard engine.edgeDrawerEnabled, let savedEdge = engine.dockedEdge else {
            engine.dockedEdge = nil
            engine.snapDrawerCollapse(0.0)
            syncDrawerRuntimeState()
            return
        }
        let result = drawerState.restoreDocked(
            edge: savedEdge,
            panelOrigin: Self.edgePoint(panel.frame.origin),
            preset: engine.sizePreset,
            screens: currentScreenBounds()
        )
        if result.restored {
            panel.setFrameOrigin(NSPoint(x: result.expandedOrigin.x, y: result.expandedOrigin.y))
            engine.dockedEdge = savedEdge
            engine.snapDrawerCollapse(1.0)
        } else {
            engine.dockedEdge = nil
            engine.snapDrawerCollapse(0.0)
        }
        syncDrawerRuntimeState()
    }

    private func undockDrawer() {
        drawerState.undock()
        engine.dockedEdge = nil
        engine.drawerPreviewEdge = nil
        engine.snapDrawerCollapse(0.0)
        syncDrawerRuntimeState()
    }

    private func handleEdgeDrawerEnabledChanged(_ enabled: Bool) {
        if !enabled && drawerState.dockedEdge != nil {
            undockDrawer()
            sound.handle(.deskSettle)
            evaluatePanelVisibility()
        }
    }

    private func syncDrawerRuntimeState() {
        guard let panel else { return }
        if drawerState.dockedEdge != nil {
            installDrawerMonitorsIfNeeded()
            panel.acceptsMouseMovedEvents = true
            if hostingView?.onPointerMoved == nil {
                hostingView?.onPointerMoved = { [weak self] in
                    self?.evaluateDrawerPointer()
                }
            }
        } else {
            teardownDrawerMonitors()
            panel.acceptsMouseMovedEvents = false
            hostingView?.onPointerMoved = nil
        }
    }

    private func expandDockedDrawerImmediately() {
        guard drawerState.expandNow() else { return }
        drawerCheckTimer?.invalidate()
        drawerCheckTimer = nil
        let now = ProcessInfo.processInfo.systemUptime
        engine.setRenderPaused(false, now: now)
        engine.setDrawerTargetCollapse(0.0)
        syncDrawerRuntimeState()
        sound.handle(.hapticTick)
        ensureHighRefreshLoop()
    }

    private func installDrawerMonitorsIfNeeded() {
        if drawerGlobalMouseMonitor == nil {
            drawerGlobalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
            ) { [weak self] _ in
                self?.evaluateDrawerPointer()
            }
        }
        if drawerLocalMouseMonitor == nil {
            drawerLocalMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
                self?.evaluateDrawerPointer()
                return event
            }
        }
    }

    private func teardownDrawerMonitors() {
        drawerCheckTimer?.invalidate()
        drawerCheckTimer = nil
        if let m = drawerGlobalMouseMonitor {
            NSEvent.removeMonitor(m)
            drawerGlobalMouseMonitor = nil
        }
        if let m = drawerLocalMouseMonitor {
            NSEvent.removeMonitor(m)
            drawerLocalMouseMonitor = nil
        }
    }

    private func scheduleDrawerCheck(after delay: Double) {
        drawerCheckTimer?.invalidate()
        let timer = Timer(timeInterval: max(0.01, delay + 0.005), repeats: false) { [weak self] _ in
            self?.drawerCheckTimer = nil
            self?.evaluateDrawerPointer()
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        drawerCheckTimer = timer
    }

    private func evaluateDrawerPointer() {
        guard let panel, drawerState.dockedEdge != nil else { return }
        let screens = currentScreenBounds()
        let origin = Self.edgePoint(panel.frame.origin)
        let chassis = EdgeDrawerGeometry.chassisRect(panelOrigin: origin, preset: engine.sizePreset)
        guard let screenIdx = EdgeDrawerGeometry.screenIndex(for: chassis, in: screens) else { return }
        let screen = screens[screenIdx]
        let mouse = Self.edgePoint(NSEvent.mouseLocation)

        let keepOpenHeld = isDraggingWindow
            || isContextMenuOpen
            || engine.mode == .adjusting
            || engine.isClutchPressed
            || !engine.pressedKeyIndices.isEmpty
        let mouseButtonsPressed = NSEvent.pressedMouseButtons != 0
        let now = ProcessInfo.processInfo.systemUptime

        let action = drawerState.handlePointerSample(
            mouseLocation: mouse,
            expandedPanelOrigin: origin,
            preset: engine.sizePreset,
            screen: screen,
            canInteract: { [weak self, weak panel] in
                guard let self, let panel else { return false }
                guard !self.isScreenAsleep && panel.occlusionState.contains(.visible) else { return false }
                if self.engine.windowLayer == .desktop && !panel.isAboveQuiet {
                    return !self.isDesktopChassisOccluded(panel: panel)
                }
                return true
            },
            keepOpenHeld: keepOpenHeld,
            mouseButtonsPressed: mouseButtonsPressed,
            now: now
        )

        switch action {
        case .none:
            drawerCheckTimer?.invalidate()
            drawerCheckTimer = nil
        case .scheduleCheck(let delay):
            scheduleDrawerCheck(after: delay)
        case .expand:
            drawerCheckTimer?.invalidate()
            drawerCheckTimer = nil
            engine.setRenderPaused(false, now: now)
            engine.setDrawerTargetCollapse(0.0)
            syncDrawerRuntimeState()
            sound.handle(.hapticTick)
            ensureHighRefreshLoop()
        case .collapse:
            drawerCheckTimer?.invalidate()
            drawerCheckTimer = nil
            if panel.isKeyWindow {
                panel.resignKey()
            }
            engine.setDrawerTargetCollapse(1.0)
            syncDrawerRuntimeState()
            ensureHighRefreshLoop()
        }
    }

    private func handleAlarmRevealIfDocked() {
        guard let panel, drawerState.isCollapsed, !isScreenAsleep else { return }
        if engine.windowLayer == .desktop && !panel.isAboveQuiet && isDesktopChassisOccluded(panel: panel) {
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard drawerState.revealBriefly(now: now) else { return }
        engine.setRenderPaused(false, now: now)
        engine.setDrawerTargetCollapse(0.0)
        syncDrawerRuntimeState()
        ensureHighRefreshLoop()
        scheduleDrawerCheck(after: EdgeDrawerGeometry.alarmRevealDuration + 0.05)
    }

    @objc private func handleScreenParametersChanged() {
        guard let panel else { return }
        let screens = currentScreenBounds()
        guard !screens.isEmpty else { return }
        var didChangePosition = false
        if drawerState.dockedEdge != nil {
            let reanchored = drawerState.reanchor(
                currentPanelOrigin: Self.edgePoint(panel.frame.origin),
                preset: engine.sizePreset,
                screens: screens
            )
            panel.setFrameOrigin(NSPoint(x: reanchored.expandedOrigin.x, y: reanchored.expandedOrigin.y))
            if !reanchored.keptDocked {
                engine.dockedEdge = nil
                engine.snapDrawerCollapse(0.0)
                syncDrawerRuntimeState()
            }
            didChangePosition = true
        }
        let visibleChassis = EdgeDrawerGeometry.chassisRect(
            panelOrigin: Self.edgePoint(panel.frame.origin),
            preset: engine.sizePreset
        )
        if !screens.contains(where: { $0.frame.intersects(visibleChassis) }) {
            undockDrawer()
            let pt = defaultTopRightOrigin(size: panel.frame.size)
            panel.setFrameOrigin(pt)
            didChangePosition = true
        }
        if didChangePosition {
            savePersistedSettings()
        }
        evaluatePanelVisibility()
    }

    // MARK: - Wallpaper-Engine-Style Occlusion Detection (Pause Desktop Render When Covered!)
    private func setupVisibilityObservers() {
        let nc = NotificationCenter.default
        let wnc = NSWorkspace.shared.notificationCenter

        nc.addObserver(
            self,
            selector: #selector(handleVisibilityChange),
            name: NSWindow.didChangeOcclusionStateNotification,
            object: panel
        )
        nc.addObserver(
            self,
            selector: #selector(handleVisibilityChange),
            name: NSWindow.didResignKeyNotification,
            object: panel
        )
        nc.addObserver(
            self,
            selector: #selector(handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        wnc.addObserver(
            self,
            selector: #selector(handleVisibilityChange),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        wnc.addObserver(
            self,
            selector: #selector(handleVisibilityChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        wnc.addObserver(
            self,
            selector: #selector(handleScreensDidSleep),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil
        )
        wnc.addObserver(
            self,
            selector: #selector(handleScreensDidWake),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )
    }

    @objc private func handleVisibilityChange() {
        evaluatePanelVisibility()
        evaluateDrawerPointer()
    }

    @objc private func handleScreensDidSleep() {
        isScreenAsleep = true
        evaluatePanelVisibility()
    }

    @objc private func handleScreensDidWake() {
        isScreenAsleep = false
        evaluatePanelVisibility()
    }

    private func evaluatePanelVisibility() {
        guard let panel else { return }
        let now = ProcessInfo.processInfo.systemUptime

        let shouldPause: Bool
        if isScreenAsleep || !panel.occlusionState.contains(.visible) {
            shouldPause = true
        } else if engine.windowLayer == .desktop && !panel.isAboveQuiet {
            // In Desktop mode: pause rendering whenever normal app windows cover the dial (just like Wallpaper Engine!)
            shouldPause = isDesktopChassisOccluded(panel: panel)
        } else {
            shouldPause = false
        }

        engine.setRenderPaused(shouldPause, now: now)
        if shouldPause && isHighRefreshRunning {
            startCalmLoop()
        } else if !shouldPause && engine.needsHighRefresh {
            ensureHighRefreshLoop()
        }
    }

    /// Lightweight 5-point occlusion check against normal opaque windows sitting above our desktop panel.
    /// Does NOT require Screen Recording permission (reads only window bounds/layer/alpha).
    private func isDesktopChassisOccluded(panel: NSPanel) -> Bool {
        guard panel.windowNumber > 0 else { return false }
        let options: CGWindowListOption = [.optionOnScreenAboveWindow, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, CGWindowID(panel.windowNumber)) as? [[String: Any]] else {
            return false
        }

        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900.0
        let visibleAppKit = EdgeDrawerGeometry.visibleChassisScreenRect(
            panelOrigin: Self.edgePoint(panel.frame.origin),
            preset: engine.sizePreset,
            edge: engine.dockedEdge,
            collapseProgress: engine.drawerCollapseProgress
        )
        guard !visibleAppKit.isEmpty else { return true }
        let cgChassis = CGRect(
            x: visibleAppKit.minX,
            y: primaryHeight - visibleAppKit.maxY,
            width: visibleAppKit.width,
            height: visibleAppKit.height
        )

        let insetX = min(CGFloat(6.0), cgChassis.width * 0.25)
        let insetY = min(CGFloat(6.0), cgChassis.height * 0.25)
        let samplePoints: [CGPoint] = [
            CGPoint(x: cgChassis.midX, y: cgChassis.midY),
            CGPoint(x: cgChassis.minX + insetX, y: cgChassis.midY),
            CGPoint(x: cgChassis.maxX - insetX, y: cgChassis.midY),
            CGPoint(x: cgChassis.midX, y: cgChassis.minY + insetY),
            CGPoint(x: cgChassis.midX, y: cgChassis.maxY - insetY)
        ]

        let myPID = ProcessInfo.processInfo.processIdentifier
        var uncovered = samplePoints

        for win in list {
            guard let layer = win[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let alpha = win[kCGWindowAlpha as String] as? Double, alpha > 0.92 else { continue }
            if let pid = win[kCGWindowOwnerPID as String] as? Int32, pid == myPID { continue }
            guard let boundsDict = win[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict),
                  rect.width > 40, rect.height > 40 else { continue }

            uncovered.removeAll { rect.contains($0) }
            if uncovered.isEmpty {
                return true
            }
        }
        return false
    }

    // MARK: - Native Menu Bar Dropdown (AirStats / MenuBarExtra Style: Non-Activating + .menu Glass!)
    private func setupMenuBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.action = #selector(togglePopover)
            btn.target = self
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
    }

    private func updateStatusItemTitle() {
        let next = engine.menuBarTitle
        guard next != lastStatusTitle else { return }
        lastStatusTitle = next
        statusItem?.button?.title = next
    }

    @objc private func togglePopover() {
        if menuPanel != nil {
            closeMenuPanel()
        } else {
            showPopover()
        }
    }

    private func showPopover(relativeTo button: NSStatusBarButton? = nil) {
        guard let btn = button ?? statusItem.button,
              let btnWindow = btn.window else { return }

        if menuPanel != nil {
            closeMenuPanel()
        }

        let panelW: CGFloat = 344
        let panelH: CGFloat = 550
        let btnScreenRect = btnWindow.convertToScreen(btn.convert(btn.bounds, to: nil))
        let screenFrame = btnWindow.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = btnScreenRect.midX - panelW / 2.0
        x = max(screenFrame.minX + 8, min(screenFrame.maxX - panelW - 8, x))
        let y = btnScreenRect.minY - panelH - 6.0
        let rect = NSRect(x: x, y: y, width: panelW, height: panelH)

        let drop = MenuBarDropdownPanel(contentRect: rect)
        drop.appearance = NSApp.effectiveAppearance
        drop.onEscape = { [weak self] in
            self?.closeMenuPanel()
        }

        // Pure native macOS frosted glass (.popover + .behindWindow + .active + maskImage).
        // NOTE: Never set layer.masksToBounds on NSVisualEffectView — it breaks behind-window blur on macOS!
        let vfx = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
        vfx.autoresizingMask = [.width, .height]
        vfx.material = .popover
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.maskImage = Self.roundedMaskImage(cornerRadius: 12)

        let prefs = PreferencesView(
            engine: engine,
            sound: sound,
            onWindowLayerChanged: { [weak self] layer in
                self?.panel.applyLayerMode(layer)
                self?.evaluatePanelVisibility()
            },
            onSizeChanged: { [weak self] in
                self?.resizePanelKeepingCenter()
            },
            onEdgeDrawerChanged: { [weak self] enabled in
                self?.handleEdgeDrawerEnabledChanged(enabled)
            },
            onCenterWidget: { [weak self] in
                self?.centerPanelOnMainScreen()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        let hosting = NSHostingView(rootView: prefs)
        hosting.frame = vfx.bounds
        hosting.autoresizingMask = [.width, .height]
        vfx.addSubview(hosting)

        drop.contentView = vfx
        drop.invalidateShadow()
        // Non-activating key presentation: never steals active app focus or switches the top-left macOS menu bar!
        drop.orderFrontRegardless()
        drop.makeKey()
        self.menuPanel = drop

        // Dismiss immediately on any click outside the menu bar dropdown
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeMenuPanel()
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let mp = self.menuPanel else { return event }
            if event.window !== mp && event.window !== self.statusItem?.button?.window {
                self.closeMenuPanel()
            }
            return event
        }
    }

    private static func roundedMaskImage(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2 + 1
        let size = NSSize(width: edge, height: edge)
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        img.resizingMode = .stretch
        return img
    }

    private func closeMenuPanel() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localClickMonitor {
            NSEvent.removeMonitor(m)
            localClickMonitor = nil
        }
        if let mp = menuPanel {
            mp.orderOut(nil)
            mp.contentView = nil
            menuPanel = nil
        }
    }

    // MARK: - Demand-Driven Dual-Mode Loop (120Hz Active Springs <-> 1Hz Ultra-Low-Power Calm)
    private func ensureHighRefreshLoop() {
        guard !isHighRefreshRunning, !engine.isRenderPaused else { return }
        isHighRefreshRunning = true
        frameTimer?.invalidate()
        lastFrameUptime = ProcessInfo.processInfo.systemUptime

        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            self?.tickLoop()
        }
        t.tolerance = 0.0
        RunLoop.main.add(t, forMode: .common)
        frameTimer = t
    }

    private func startCalmLoop() {
        if frameTimer != nil && !isHighRefreshRunning { return }
        isHighRefreshRunning = false
        frameTimer?.invalidate()
        lastFrameUptime = ProcessInfo.processInfo.systemUptime

        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickLoop()
        }
        // Allow macOS Energy Coalescing to batch our 1Hz timer with system ticks -> near-0% CPU!
        t.tolerance = 0.15
        RunLoop.main.add(t, forMode: .common)
        frameTimer = t
    }

    private func tickLoop() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = now - lastFrameUptime
        lastFrameUptime = now

        // In calm 1Hz desktop mode, softly re-check occlusion so moving/minimizing windows wakes or pauses cleanly
        if !isHighRefreshRunning && engine.windowLayer == .desktop {
            evaluatePanelVisibility()
        }
        if !isHighRefreshRunning && drawerState.isExpanded {
            evaluateDrawerPointer()
        }

        engine.stepFrame(dt: dt, now: now)
        updateStatusItemTitle()

        // Automatically drop from 120Hz -> 1Hz the instant all mechanical springs come to rest!
        if isHighRefreshRunning && !engine.needsHighRefresh {
            startCalmLoop()
        }
    }

    // MARK: - Persistence
    private func syncSoundPreferences() {
        sound.scrollSound = engine.scrollSound
        sound.scrollScaleEnabled = engine.scrollScaleEnabled
        sound.presetSound = engine.presetSound
        sound.alarmSound = engine.alarmSound
        sound.muted = engine.soundMuted
        sound.hapticsEnabled = engine.hapticsEnabled
    }

    private func readPersistedSettings() -> PersistedSettings? {
        guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey) else { return nil }
        return try? JSONDecoder().decode(PersistedSettings.self, from: data)
    }

    private func loadPersistedSettings() {
        if let saved = readPersistedSettings() {
            engine.applySettings(saved)
        }
    }

    private func savePersistedSettings() {
        let origin: (Double, Double)? = panel.map { (Double($0.frame.origin.x), Double($0.frame.origin.y)) }
        let s = engine.exportSettings(windowOrigin: origin)
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}

/// Pure native macOS Menu Bar dropdown panel (AirStats / Control Center / MenuBarExtra style):
/// - No legacy popover arrow, non-activating (never steals top-left app menu bar),
/// - Stays crisp frosted `.menu` glass (`state = .active`) even without activating the app.
final class MenuBarDropdownPanel: NSPanel {
    var onEscape: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
