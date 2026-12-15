import AppKit
import SwiftUI
import LinkageCore

/// Borderless transparent NSPanel that acts like a native macOS desktop instrument:
/// - Desktop layer (sits on wallpaper, never blocks normal windows) OR Floating HUD layer!
/// - Receives hardware-exact scrollWheel (`hasPreciseScrollingDeltas`!), two-stage `keyDown`/`keyUp`,
///   and right-click context menu!
final class LinkagePanel: NSPanel {
    private let engine: TimerEngine
    var onContextMenuAction: ((String) -> Void)?

    init(engine: TimerEngine, contentRect: NSRect) {
        self.engine = engine
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = false
        ignoresMouseEvents = false

        applyLayerMode(engine.windowLayer)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Quiet may temporarily lift this panel. Never change the user's saved layer.
    private(set) var isAboveQuiet = false
    private var quietWatchdog: Timer?

    func observeQuietLayer() {
        let refresh = #selector(quietVisibilityChanged)
        DistributedNotificationCenter.default().addObserver(
            self, selector: refresh, name: .init("local.yushen.quietmotion.visibilityChanged"), object: nil
        )
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didTerminateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(self, selector: refresh, name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: refresh, name: NSWindow.didChangeScreenNotification, object: self)
        NotificationCenter.default.addObserver(self, selector: refresh, name: NSApplication.didUnhideNotification, object: NSApp)
        refreshQuietLayer()
    }

    @objc private func quietVisibilityChanged() {
        refreshQuietLayer()
        // WindowServer may still be publishing the new order as the hint arrives.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.refreshQuietLayer() }
    }

    private func refreshQuietLayer() {
        let lift = isVisible && !NSApp.isHidden && hasQuietWindowOnScreen()
        guard lift != isAboveQuiet else { return }
        isAboveQuiet = lift
        applyLayerMode(engine.windowLayer)
        // An accessory process can disappear without delivering a final notification.
        quietWatchdog?.invalidate()
        quietWatchdog = lift ? Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.refreshQuietLayer()
        } : nil
    }

    private func hasQuietWindowOnScreen() -> Bool {
        guard let display = screen?.frame, let primary = NSScreen.screens.first else { return false }
        let ids = ["local.yushen.quietmotion.central", "local.yushen.quietmotion.ember", "local.yushen.quietmotion.product"]
        let pids = Set(ids.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .filter { !$0.isTerminated && !$0.isHidden }.map(\.processIdentifier))
        guard !pids.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        let target = CGRect(x: display.minX, y: primary.frame.height - display.maxY,
                            width: display.width, height: display.height)
        return windows.contains { entry in
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  layer == 2 || layer == NSWindow.Level.screenSaver.rawValue - 3,
                  let alpha = entry[kCGWindowAlpha as String] as? Double, alpha > 0,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return target.insetBy(dx: -1, dy: -1).contains(rect) && rect.insetBy(dx: -1, dy: -1).contains(target)
        }
    }

    func applyLayerMode(_ mode: WindowLayerMode) {
        if isAboveQuiet {
            level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 2)
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            return
        }
        switch mode {
        case .desktop:
            // Sits cleanly right above desktop icons, never covering normal windows!
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        case .floating:
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        }
    }

    override func becomeKey() {
        super.becomeKey()
        engine.isFocused = true
    }

    override func resignKey() {
        super.resignKey()
        engine.isFocused = false
        engine.releaseAllHeldKeys()
    }

    // Hardware-exact scroll interception (100% accurate Trackpad vs Notched Mouse Wheel!)
    override func scrollWheel(with event: NSEvent) {
        let pt = event.locationInWindow
        let size = contentView?.bounds.size ?? frame.size
        guard engine.sizePreset.containsChassisPoint(
            x: Double(pt.x),
            y: Double(pt.y),
            panelWidth: Double(size.width),
            panelHeight: Double(size.height)
        ) else {
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let isTrackpad = event.hasPreciseScrollingDeltas
        let isMomentum = !event.momentumPhase.isEmpty
        let deltaY = Double(event.scrollingDeltaY)
        let shiftHeld = event.modifierFlags.contains(.shift)

        // AppKit's scrollingDeltaY is positive when scrolling UP on classic mouse wheel & natural down;
        // unify cleanly via TimerEngine.signedWheelDelta so direction NEVER flips across devices!
        engine.handleScroll(
            rawDeltaY: deltaY,
            isPreciseTrackpad: isTrackpad,
            shiftHeld: shiftHeld,
            isMomentum: isMomentum,
            now: now
        )
    }

    // Two-stage mechanical keyboard Downstroke
    override func keyDown(with event: NSEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        let mods = event.modifierFlags.intersection([.command, .control, .option])

        // Cmd+Z Undo
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            engine.performUndo()
            return
        }

        // Focused 1–4 direct physical keycap downstroke
        if mods.isEmpty, let idx = parseGearKeyIndex(event) {
            if !event.isARepeat {
                engine.keyGearDown(index: idx, now: now)
            }
            return
        }

        switch event.keyCode {
        case 49: // Space -> Central Push-Clutch / Top Plunger Downstroke
            if !event.isARepeat {
                engine.pressClutchDown()
            }
        case 126, 124: // Up / Right Arrow
            engine.stepMinuteByKeyboard(dir: 1, now: now)
        case 125, 123: // Down / Left Arrow
            engine.stepMinuteByKeyboard(dir: -1, now: now)
        case 53: // Escape
            if engine.undoSnapshot != nil {
                engine.performUndo()
            } else if engine.mode == .done || engine.mode == .paused {
                engine.returnToNeutral()
            } else {
                resignKey()
            }
        default:
            super.keyDown(with: event)
        }
    }

    // Two-stage mechanical keyboard Upstroke (Spring Rebound!)
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { // Space Upstroke -> Unified with dial tap (single toggle, double-tap -> Clock!)
            if engine.isClutchPressed {
                engine.handleDialTap(now: ProcessInfo.processInfo.systemUptime)
            }
            return
        }
        if let idx = parseGearKeyIndex(event) {
            engine.keyGearUp(index: idx)
            return
        }
        super.keyUp(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let pt = event.locationInWindow
        let size = contentView?.bounds.size ?? frame.size
        guard engine.sizePreset.containsInteractivePoint(
            x: Double(pt.x),
            y: Double(pt.y),
            panelWidth: Double(size.width),
            panelHeight: Double(size.height)
        ) else {
            return
        }
        let menu = NSMenu()

        let layerTitle = engine.windowLayer == .desktop ? "切换为置顶悬浮层" : "切换为桌面组件层"
        let layerItem = NSMenuItem(title: layerTitle, action: #selector(menuToggleLayer), keyEquivalent: "")
        layerItem.target = self
        menu.addItem(layerItem)

        let themeSubmenu = NSMenu()
        for t in InstrumentTheme.allCases {
            let item = NSMenuItem(title: t.displayName, action: #selector(menuSelectTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = t.rawValue
            item.state = (t == engine.theme) ? .on : .off
            themeSubmenu.addItem(item)
        }
        let themeRoot = NSMenuItem(title: "外观主题", action: nil, keyEquivalent: "")
        themeRoot.submenu = themeSubmenu
        menu.addItem(themeRoot)

        menu.addItem(.separator())

        let prefsItem = NSMenuItem(title: "打开音色台与设置…", action: #selector(menuOpenPrefs), keyEquivalent: ",")
        prefsItem.target = self
        menu.addItem(prefsItem)

        let neutralItem = NSMenuItem(title: "回到空挡时钟", action: #selector(menuReturnNeutral), keyEquivalent: "")
        neutralItem.target = self
        menu.addItem(neutralItem)

        let centerItem = NSMenuItem(title: "居中复位位置", action: #selector(menuCenterWidget), keyEquivalent: "")
        centerItem.target = self
        menu.addItem(centerItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 Linkage", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: contentView!)
    }

    @objc private func menuToggleLayer() { onContextMenuAction?("toggleLayer") }
    @objc private func menuOpenPrefs() { onContextMenuAction?("openPrefs") }
    @objc private func menuReturnNeutral() { engine.returnToNeutral() }
    @objc private func menuCenterWidget() { onContextMenuAction?("center") }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    @objc private func menuSelectTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let theme = InstrumentTheme(rawValue: raw) else { return }
        engine.theme = theme
        engine.onSettingsChanged?()
    }

    private func parseGearKeyIndex(_ event: NSEvent) -> Int? {
        // Key codes for top-row 1,2,3,4 (18,19,20,21) & numpad 1,2,3,4 (83,84,85,86)
        switch event.keyCode {
        case 18, 83: return 0
        case 19, 84: return 1
        case 20, 85: return 2
        case 21, 86: return 3
        default:
            if let ch = event.charactersIgnoringModifiers {
                if ch == "1" { return 0 }
                if ch == "2" { return 1 }
                if ch == "3" { return 2 }
                if ch == "4" { return 3 }
            }
            return nil
        }
    }
}

/// Lightweight NSHostingView allowing immediate first-click interaction without mouseMoved overhead.
final class LinkageHostingView<Content: View>: NSHostingView<Content> {
    var hitTestFilter: ((NSPoint, NSSize) -> Bool)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let filter = hitTestFilter {
            let local = convert(point, from: superview)
            // NSHostingView is flipped (top-left origin), while filter expects bottom-left coordinates.
            let bottomLeftPoint = NSPoint(
                x: local.x,
                y: isFlipped ? bounds.height - local.y : local.y
            )
            if !filter(bottomLeftPoint, bounds.size) {
                return nil
            }
        }
        return super.hitTest(point)
    }
}
