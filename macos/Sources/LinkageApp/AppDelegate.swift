import AppKit
import Combine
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
    private var popover: NSPopover!
    private var frameTimer: Timer?
    private var lastFrameUptime: Double = ProcessInfo.processInfo.systemUptime
    private var dragOriginOnBegin: NSPoint = .zero
    private var dragMouseScreenOnBegin: NSPoint = .zero
    private var cancellables: Set<AnyCancellable> = []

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

        setupDesktopPanel()
        setupMenuBarItem()
        startPhysicsLoop()

        // Observe timer ticks / mode / stopwatch changes for live menu bar readout
        Publishers.CombineLatest4(engine.$mode, engine.$remainingSeconds, engine.$elapsedSeconds, engine.$wallMinute)
            .throttle(for: .milliseconds(250), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _, _, _, _ in
                self?.updateStatusItemTitle()
            }
            .store(in: &cancellables)
    }

    func applicationWillTerminate(_ notification: Notification) {
        savePersistedSettings()
    }

    // MARK: - Panel Setup
    private func panelDimensions(for preset: WidgetSizePreset) -> NSSize {
        NSSize(width: preset.chassisSize + 72, height: preset.chassisSize + 90)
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
            },
            onFocusRequest: { [weak self] in
                guard let self else { return }
                self.panel.makeKey()
            }
        )

        let host = LinkageHostingView(rootView: rootView)
        host.onMouseExit = { [weak self] in
            self?.engine.targetHoverX = 0
            self?.engine.targetHoverY = 0
        }
        p.contentView = host
        p.orderFrontRegardless()
        self.panel = p
    }

    private func initialWindowOrigin(size: NSSize) -> NSPoint {
        if let saved = readPersistedSettings(),
           let x = saved.windowX, let y = saved.windowY {
            let pt = NSPoint(x: x, y: y)
            // Ensure saved point lies on a currently connected display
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
            x: vis.maxX - size.width - 36,
            y: vis.maxY - size.height - 28
        )
    }

    private func resizePanelKeepingCenter() {
        let oldCenter = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let newSize = panelDimensions(for: engine.sizePreset)
        let newOrigin = NSPoint(x: oldCenter.x - newSize.width / 2, y: oldCenter.y - newSize.height / 2)
        panel.setFrame(NSRect(origin: newOrigin, size: newSize), display: true, animate: true)
        savePersistedSettings()
    }

    private func centerPanelOnMainScreen() {
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let sz = panel.frame.size
        let pt = NSPoint(x: vis.midX - sz.width / 2, y: vis.midY - sz.height / 2)
        panel.setFrameOrigin(pt)
        sound.handle(.deskSettle)
        savePersistedSettings()
    }

    private func handleContextMenuAction(_ action: String) {
        switch action {
        case "toggleLayer":
            engine.windowLayer = (engine.windowLayer == .desktop) ? .floating : .desktop
            panel.applyLayerMode(engine.windowLayer)
            savePersistedSettings()
        case "openPrefs":
            showPopover()
        case "center":
            centerPanelOnMainScreen()
        default:
            break
        }
    }

    // MARK: - Menu Bar Status Item & Popover
    private func setupMenuBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.action = #selector(togglePopover)
            btn.target = self
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
        updateStatusItemTitle()

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentSize = NSSize(width: 344, height: 550)
        pop.contentViewController = NSHostingController(
            rootView: PreferencesView(
                engine: engine,
                sound: sound,
                onWindowLayerChanged: { [weak self] layer in
                    self?.panel.applyLayerMode(layer)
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
        )
        self.popover = pop
    }

    private func updateStatusItemTitle() {
        guard let btn = statusItem?.button else { return }
        switch engine.mode {
        case .idle:
            btn.title = "◉"
        case .adjusting:
            btn.title = engine.isStopwatch ? "◎ ∞" : "◎ \(engine.formattedMMSS(engine.remainingSeconds))"
        case .running:
            if engine.isStopwatch {
                btn.title = "▲ \(engine.formattedStopwatch(engine.elapsedSeconds))"
            } else {
                btn.title = "● \(engine.formattedMMSS(engine.remainingSeconds))"
            }
        case .paused:
            if engine.isStopwatch {
                btn.title = "❚❚ ▲ \(engine.formattedStopwatch(engine.elapsedSeconds))"
            } else {
                btn.title = "❚❚ \(engine.formattedMMSS(engine.remainingSeconds))"
            }
        case .done:
            btn.title = "◉ 00:00"
        }
    }

    @objc private func togglePopover() {
        guard let btn = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover(relativeTo: btn)
        }
    }

    private func showPopover(relativeTo button: NSStatusBarButton? = nil) {
        guard let btn = button ?? statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
    }

    // MARK: - 120Hz ProMotion High-Refresh Frame Loop
    private func startPhysicsLoop() {
        lastFrameUptime = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let dt = now - self.lastFrameUptime
            self.lastFrameUptime = now
            self.engine.stepFrame(dt: dt, now: now)
        }
        t.tolerance = 0.0
        RunLoop.main.add(t, forMode: .common)
        frameTimer = t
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
