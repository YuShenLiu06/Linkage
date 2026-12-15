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

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadPersistedSettings()
        syncSoundPreferences()

        engine.onEffect = { [weak self] effect in
            self?.sound.handle(effect)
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

        let rootView = InstrumentView(
            engine: engine,
            onBeginWindowDrag: { [weak self] in
                guard let self else { return }
                self.dragOriginOnBegin = self.panel.frame.origin
                self.dragMouseScreenOnBegin = NSEvent.mouseLocation
                self.ensureHighRefreshLoop()
            },
            onMoveWindowDrag: { [weak self] in
                guard let self else { return }
                // Use absolute AppKit screen coordinates (NSEvent.mouseLocation) -> ZERO window feedback flicker!
                let cur = NSEvent.mouseLocation
                let nextOrigin = NSPoint(
                    x: self.dragOriginOnBegin.x + (cur.x - self.dragMouseScreenOnBegin.x),
                    y: self.dragOriginOnBegin.y + (cur.y - self.dragMouseScreenOnBegin.y)
                )
                self.panel.setFrameOrigin(nextOrigin)
            },
            onEndWindowDrag: { [weak self] in
                guard let self else { return }
                self.sound.handle(.deskSettle)
                self.savePersistedSettings()
                self.evaluatePanelVisibility()
            },
            onFocusRequest: { [weak self] in
                guard let self else { return }
                self.panel.makeKey()
                self.engine.setRenderPaused(false, now: ProcessInfo.processInfo.systemUptime)
                self.ensureHighRefreshLoop()
            }
        )

        let hosting = LinkageHostingView(rootView: rootView)
        hosting.hitTestFilter = { [weak self] point, size in
            guard let self else { return false }
            return self.engine.sizePreset.containsInteractivePoint(
                x: Double(point.x),
                y: Double(point.y),
                panelWidth: Double(size.width),
                panelHeight: Double(size.height)
            )
        }
        p.contentView = hosting
        p.orderFrontRegardless()
        self.panel = p
        p.observeQuietLayer()
    }

    private func initialWindowOrigin(size: NSSize) -> NSPoint {
        if let saved = readPersistedSettings(),
           let x = saved.windowX, let y = saved.windowY {
            let pt = NSPoint(x: x, y: y)
            let rect = NSRect(origin: pt, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                return pt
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
        let oldCenter = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let newSize = panelDimensions(for: engine.sizePreset)
        let newOrigin = NSPoint(x: oldCenter.x - newSize.width / 2, y: oldCenter.y - newSize.height / 2)
        panel.setFrame(NSRect(origin: newOrigin, size: newSize), display: true, animate: true)
        savePersistedSettings()
        evaluatePanelVisibility()
    }

    private func centerPanelOnMainScreen() {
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
        case "center":
            centerPanelOnMainScreen()
        default:
            break
        }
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

        // Convert visible square chassis frame from AppKit (bottom-left) to CG (top-left primary screen) coordinates
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900.0
        let f = panel.frame
        let chassisSize = engine.sizePreset.chassisSize
        let chassisAppKit = NSRect(
            x: f.minX + (f.width - chassisSize) / 2.0,
            y: f.minY + WidgetSizePreset.bottomPadding,
            width: chassisSize,
            height: chassisSize
        )
        let cgChassis = CGRect(
            x: chassisAppKit.minX,
            y: primaryHeight - chassisAppKit.maxY,
            width: chassisAppKit.width,
            height: chassisAppKit.height
        )

        let inset: CGFloat = 14.0
        let samplePoints: [CGPoint] = [
            CGPoint(x: cgChassis.midX, y: cgChassis.midY),
            CGPoint(x: cgChassis.minX + inset, y: cgChassis.minY + inset),
            CGPoint(x: cgChassis.maxX - inset, y: cgChassis.minY + inset),
            CGPoint(x: cgChassis.minX + inset, y: cgChassis.maxY - inset),
            CGPoint(x: cgChassis.maxX - inset, y: cgChassis.maxY - inset)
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
