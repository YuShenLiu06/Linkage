import Foundation

public final class TimerEngine: ObservableObject {
    public static let minMinutes = 1
    public static let maxMinutes = 60
    public static let engageIdleWaitSec: Double = 0.50
    public static let engageSweepSec: Double = 0.72
    public static let baseDetentDwellSec: Double = 0.20
    public static let maxDetentDwellSec: Double = 0.44
    public static let doubleClickWindowSec: Double = 0.48
    public static let mouseBreakoutWindowSec: Double = 0.72

    // MARK: - Observable State
    @Published public var mode: TimerMode = .idle
    @Published public var isStopwatch: Bool = false
    @Published public var totalSeconds: Double = 30 * 60
    @Published public var remainingSeconds: Double = 30 * 60 {
        didSet { liveRemainingSeconds = remainingSeconds }
    }
    @Published public var elapsedSeconds: Double = 0 {
        didSet { liveElapsedSeconds = elapsedSeconds }
    }
    @Published public var zenithFaceIdx: Int = 0
    @Published public var bezelPresets: [Int] = [30, 60, 5, 15] // 0 represents ∞ (Stopwatch!)

    @Published public var theme: InstrumentTheme = .noirGold
    @Published public var motionVariant: MotionVariant = .tightAll
    @Published public var scrollSound: ScrollSoundProfile = .mahjong
    @Published public var scrollScaleEnabled: Bool = true
    @Published public var presetSound: PresetSoundProfile = .fortniteHit
    @Published public var alarmSound: AlarmSoundProfile = .warmBell
    @Published public var soundMuted: Bool = false
    @Published public var wheelInverted: Bool = false
    @Published public var idleDisplay: IdleDisplayMode = .clock
    @Published public var sizePreset: WidgetSizePreset = .medium
    @Published public var windowLayer: WindowLayerMode = .desktop
    @Published public var hapticsEnabled: Bool = true
    @Published public var edgeDrawerEnabled: Bool = true
    @Published public var dockedEdge: DockEdge? = nil
    @Published public var drawerPreviewEdge: DockEdge? = nil

    // Live tactile visual state
    @Published public var isFocused: Bool = false
    @Published public var isClutchPressed: Bool = false
    @Published public var pressedKeyIndices: Set<Int> = []
    @Published public var lockFlashedFaceIdx: Int? = nil
    @Published public var digitBumpState: Int = 0 // 0=none, 1=normal, 2=detent
    @Published public var tensionRatio: Double = 0
    @Published public var isTensionVisible: Bool = false
    @Published public var lockArcProgress: Double = 0
    @Published public var isLockArcSweeping: Bool = false

    // Ephemeral contextual messages
    @Published public var lockHintMessage: String? = nil
    @Published public var undoSnapshot: UndoSnapshot? = nil
    @Published public var undoLabel: String? = nil

    // Physics state (updated at 60Hz via stepFrame)
    @Published public var shellRollZ: Double = 0
    @Published public var screenCounterZ: Double = 0
    @Published public var ratchetVisualAngle: Double = 0
    @Published public var strainZ: Double = 0
    @Published public var bounceY: Double = 0
    @Published public var pressDepth: Double = 0
    @Published public var dragSwayZ: Double = 0
    @Published public var dragLift: Double = 0
    @Published public var drawerCollapseProgress: Double = 0

    // Live wall clock cache
    @Published public var wallHour: Int = 12
    @Published public var wallMinute: Int = 0
    @Published public var wallSecond: Int = 0

    // Render pause state (Wallpaper-style occlusion pause: 0 desktop rendering when hidden; menu bar stays live!)
    public private(set) var isRenderPaused: Bool = false

    // Effect callback (wired to native SoundEngine + NSHapticFeedbackManager)
    public var onEffect: ((EngineEffect) -> Void)?
    public var onSettingsChanged: (() -> Void)?
    public var onWakeHighRefresh: (() -> Void)?

    // MARK: - Internal Physics & Input Tracking
    public var targetShellRollZ: Double = 0
    private var shellVelZ: Double = 0
    private var bounceVelY: Double = 0
    public var targetStrainZ: Double = 0
    public var targetRatchetVisualAngle: Double = 0
    public var targetPressDepth: Double = 0
    public var targetDragSwayZ: Double = 0
    public var targetDragLift: Double = 0
    private var targetDrawerCollapseProgress: Double = 0
    private var drawerCollapseVel: Double = 0

    private var liveRemainingSeconds: Double = 30 * 60
    private var liveElapsedSeconds: Double = 0

    private var fluidMinutes: Double = 30
    private var lastWheelTime: Double = 0
    private var lastWheelDir: Int = 0
    private var lastWheelDirTime: Double = 0
    private var scrollVelocity: Double = 0

    private var scrollStreak: Int = 0
    private var lastStepCommitTime: Double = 0

    private var mouseDwellUntil: Double = 0
    private var mouseDetentResist: (min: Int, dir: Int, time: Double)? = nil
    private var mouseLockResist: (dir: Int, time: Double)? = nil

    private var tpDwellUntil: Double = 0
    private var tpDwellDuration: Double = 0
    private var tpDwellBaseRatio: Double = 0
    private var tpDetentEscapeAccum: Double = 0
    private var tpLockPushAccum: Double = 0
    private var tpScrollAudioAccum: Double = 0
    private var tpBypassDetentSlot: Int? = nil
    private var strainDecayDeadline: Double = 0

    private var engageSweepStartAt: Double = 0
    private var engageDeadlineAt: Double = 0

    private var lastLockedBezelClick: (faceIdx: Int, time: Double)? = nil
    private var lastDialClickTime: Double = 0
    private var preDialClickSnapshot: UndoSnapshot? = nil
    private var lockHintHideAt: Double = 0
    private var undoHideAt: Double = 0
    private var lockFlashClearAt: Double = 0
    private var digitBumpClearAt: Double = 0

    private var lastWallClockRefresh: Double = 0

    public init() {
        refreshWallClock(nowDate: Date())
    }

    // MARK: - Computed Helpers
    public var sortedKeyGears: [Int] {
        // Put positive durations ascending, and 0 (∞ Stopwatch) ALWAYS last (largest)!
        bezelPresets.sorted { a, b in
            if a == 0 { return false }
            if b == 0 { return true }
            return a < b
        }
    }

    public var detentMinutes: [Int] {
        // Positive preset detents only; ∞ sits one step above 60!
        Array(Set(bezelPresets.filter { $0 > 0 })).sorted()
    }

    public var currentMinuteReadout: Int {
        if isStopwatch { return 0 }
        return mode == .adjusting ? max(1, Int(round(remainingSeconds / 60.0))) : max(1, Int(round(totalSeconds / 60.0)))
    }

    public var isZenithAligned: Bool {
        if mode == .idle { return true }
        if isStopwatch { return bezelPresets[zenithFaceIdx] == 0 }
        return bezelPresets.firstIndex(of: currentMinuteReadout) == zenithFaceIdx
    }

    public var isCustomRatchet: Bool {
        if mode == .idle { return false }
        if isStopwatch { return !bezelPresets.contains(0) }
        return !bezelPresets.contains(currentMinuteReadout)
    }

    public func formattedMMSS(_ seconds: Double) -> String {
        let s = max(0, Int(ceil(seconds)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    public func formattedStopwatch(_ seconds: Double) -> String {
        let s = max(0, Int(floor(seconds)))
        if s >= 3600 {
            let hrs = s / 3600
            let mins = (s % 3600) / 60
            return String(format: "%02d:%02d", hrs, mins)
        }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    public var formattedWallClock: String {
        String(format: "%02d:%02d", wallHour, wallMinute)
    }

    /// Always-accurate Menu Bar string (reads live internal counters even while desktop rendering is paused!)
    public var menuBarTitle: String {
        switch mode {
        case .idle:
            return "◉"
        case .adjusting:
            return isStopwatch ? "◎ ∞" : "◎ \(formattedMMSS(liveRemainingSeconds))"
        case .running:
            return isStopwatch
                ? "▲ \(formattedStopwatch(liveElapsedSeconds))"
                : "● \(formattedMMSS(liveRemainingSeconds))"
        case .paused:
            return isStopwatch
                ? "❚❚ ▲ \(formattedStopwatch(liveElapsedSeconds))"
                : "❚❚ \(formattedMMSS(liveRemainingSeconds))"
        case .done:
            return "◉ 00:00"
        }
    }

    /// True only while physical springs, sweeps, or micro-flashes are actively moving (drives 120Hz -> 1Hz auto-throttle).
    public var needsHighRefresh: Bool {
        if isRenderPaused { return false }
        if isLockArcSweeping || engageSweepStartAt > 0 { return true }
        if strainDecayDeadline > 0 || lockFlashClearAt > 0 || digitBumpClearAt > 0 { return true }
        if abs(targetShellRollZ - shellRollZ) > 0.08 || abs(shellVelZ) > 0.4 { return true }
        if abs(bounceY) > 0.05 || abs(bounceVelY) > 0.2 { return true }
        if abs(dragSwayZ - targetDragSwayZ) > 0.02 || abs(dragSwayZ) > 0.02 { return true }
        if abs(dragLift - targetDragLift) > 0.005 || abs(dragLift) > 0.005 { return true }
        if abs(strainZ - targetStrainZ) > 0.02 || abs(strainZ) > 0.02 { return true }
        if abs(pressDepth - targetPressDepth) > 0.005 || abs(pressDepth) > 0.005 { return true }
        if abs(ratchetVisualAngle - targetRatchetVisualAngle) > 0.02 || abs(ratchetVisualAngle) > 0.02 { return true }
        if abs(targetDrawerCollapseProgress - drawerCollapseProgress) > 0.002 || abs(drawerCollapseVel) > 0.02 { return true }
        return false
    }

    public func setDrawerTargetCollapse(_ target: Double) {
        let clamped = max(0.0, min(1.0, target))
        if isRenderPaused {
            snapDrawerCollapse(clamped)
            return
        }
        guard abs(targetDrawerCollapseProgress - clamped) > 0.0001 || abs(drawerCollapseProgress - clamped) > 0.002 else {
            return
        }
        targetDrawerCollapseProgress = clamped
        wakeHighRefresh()
    }

    public func snapDrawerCollapse(_ value: Double) {
        let clamped = max(0.0, min(1.0, value))
        targetDrawerCollapseProgress = clamped
        drawerCollapseVel = 0
        if drawerCollapseProgress != clamped {
            drawerCollapseProgress = clamped
        }
    }

    public func wakeHighRefresh() {
        guard !isRenderPaused else { return }
        onWakeHighRefresh?()
    }

    /// Wallpaper-Engine-style occlusion pause: freezes all SwiftUI dial publications when hidden,
    /// while keeping timer math, completion alarms, and `menuBarTitle` 100% live.
    public func setRenderPaused(_ paused: Bool, now: Double, nowDate: Date = Date()) {
        guard isRenderPaused != paused else { return }
        isRenderPaused = paused
        if paused {
            drawerCollapseVel = 0
            if drawerCollapseProgress != targetDrawerCollapseProgress {
                drawerCollapseProgress = targetDrawerCollapseProgress
            }
        } else {
            // Immediately flush live state to visible dial on wake!
            if abs(remainingSeconds - liveRemainingSeconds) > 0.001 {
                remainingSeconds = liveRemainingSeconds
            }
            if abs(elapsedSeconds - liveElapsedSeconds) > 0.001 {
                elapsedSeconds = liveElapsedSeconds
            }
            lastWallClockRefresh = now
            refreshWallClock(nowDate: nowDate)
            if needsHighRefresh {
                onWakeHighRefresh?()
            }
        }
    }

    // MARK: - Persistence
    public func exportSettings(windowOrigin: (Double, Double)? = nil) -> PersistedSettings {
        var s = PersistedSettings()
        s.mode = (mode == .adjusting) ? .running : mode
        s.isStopwatch = isStopwatch
        s.totalSeconds = totalSeconds
        s.remainingSeconds = liveRemainingSeconds
        s.elapsedSeconds = liveElapsedSeconds
        s.zenithFaceIdx = zenithFaceIdx
        s.savedAtEpoch = Date().timeIntervalSince1970
        s.bezelPresets = bezelPresets
        s.theme = theme
        s.motionVariant = motionVariant
        s.scrollSound = scrollSound
        s.scrollScaleEnabled = scrollScaleEnabled
        s.presetSound = presetSound
        s.alarmSound = alarmSound
        s.soundMuted = soundMuted
        s.wheelInverted = wheelInverted
        s.idleDisplay = idleDisplay
        s.sizePreset = sizePreset
        s.windowLayer = windowLayer
        s.hapticsEnabled = hapticsEnabled
        s.edgeDrawerEnabled = edgeDrawerEnabled
        s.dockedEdge = edgeDrawerEnabled ? dockedEdge : nil
        s.windowX = windowOrigin?.0
        s.windowY = windowOrigin?.1
        return s
    }

    public func applySettings(_ s: PersistedSettings, nowEpoch: Double = Date().timeIntervalSince1970) {
        if s.bezelPresets.count == 4 && s.bezelPresets.allSatisfy({ $0 >= 0 && $0 <= Self.maxMinutes }) {
            bezelPresets = s.bezelPresets
        }
        theme = s.theme
        motionVariant = s.motionVariant
        scrollSound = s.scrollSound
        scrollScaleEnabled = s.scrollScaleEnabled
        presetSound = s.presetSound
        alarmSound = s.alarmSound
        soundMuted = s.soundMuted
        wheelInverted = s.wheelInverted
        idleDisplay = s.idleDisplay
        sizePreset = s.sizePreset
        windowLayer = s.windowLayer
        hapticsEnabled = s.hapticsEnabled
        edgeDrawerEnabled = s.edgeDrawerEnabled
        dockedEdge = s.edgeDrawerEnabled ? s.dockedEdge : nil

        let clampedFace = max(0, min(3, s.zenithFaceIdx))
        zenithFaceIdx = clampedFace
        let startAngle = Double(-clampedFace * 90)
        targetShellRollZ = startAngle
        shellRollZ = startAngle
        screenCounterZ = -startAngle

        isStopwatch = s.isStopwatch
        totalSeconds = max(60, min(Double(Self.maxMinutes * 60), s.totalSeconds))
        var rem = max(0, s.remainingSeconds)
        var elap = max(0, s.elapsedSeconds)
        if s.mode == .running && s.savedAtEpoch > 0 {
            let delta = max(0, nowEpoch - s.savedAtEpoch)
            if isStopwatch {
                elap += delta
            } else {
                rem = max(0, rem - delta)
            }
        }
        remainingSeconds = rem
        elapsedSeconds = elap
        fluidMinutes = isStopwatch ? Double(Self.maxMinutes + 1) : max(1, rem / 60.0)

        switch s.mode {
        case .running:
            mode = (isStopwatch || rem > 0) ? .running : .done
        case .paused:
            mode = (isStopwatch || rem > 0) ? .paused : .idle
        case .done:
            mode = .done
        case .idle, .adjusting:
            mode = .idle
            let zMin = bezelPresets[zenithFaceIdx]
            isStopwatch = (zMin == 0)
            if zMin > 0 {
                remainingSeconds = Double(zMin * 60)
                totalSeconds = remainingSeconds
            } else {
                elapsedSeconds = 0
            }
        }
    }

    public func updateCustomPreset(faceIdx: Int, minutes: Int) {
        guard faceIdx >= 0 && faceIdx < 4 else { return }
        // 0 means ∞ (Stopwatch preset!)
        let clamped = max(0, min(Self.maxMinutes, minutes))
        bezelPresets[faceIdx] = clamped
        if mode == .idle && faceIdx == zenithFaceIdx {
            if clamped == 0 {
                isStopwatch = true
                elapsedSeconds = 0
                fluidMinutes = Double(Self.maxMinutes + 1)
            } else {
                isStopwatch = false
                totalSeconds = Double(clamped * 60)
                remainingSeconds = totalSeconds
                fluidMinutes = Double(clamped)
            }
        }
        emit(.detentSnap(presetMin: clamped == 0 ? 60 : clamped))
        onSettingsChanged?()
    }

    public func resetDefaultPresets() {
        bezelPresets = [30, 60, 5, 15]
        if mode == .idle {
            let zMin = bezelPresets[zenithFaceIdx]
            isStopwatch = false
            totalSeconds = Double(zMin * 60)
            remainingSeconds = totalSeconds
            fluidMinutes = Double(zMin)
        }
        emit(.detentSnap(presetMin: 30))
        onSettingsChanged?()
    }

    // MARK: - Unified Scroll Input (Hardware-Exact Mouse vs Trackpad!)
    public func signedWheelDelta(rawDeltaY: Double) -> Double {
        // Unified invariant across ALL cursor positions, screen locations, rotations, and hardware:
        // Positive = increase (+), Negative = decrease (-).
        // On AppKit macOS: scrolling wheel UP (classic) sends deltaY > 0!
        // Let's keep standard = deltaY > 0 => +, inverted flips cleanly.
        return wheelInverted ? -rawDeltaY : rawDeltaY
    }

    public func handleScroll(rawDeltaY: Double, isPreciseTrackpad: Bool, shiftHeld: Bool, isMomentum: Bool = false, now: Double) {
        guard abs(rawDeltaY) > 0.05 else { return }
        if isPreciseTrackpad && isMomentum && abs(rawDeltaY) < 0.6 {
            return
        }
        lockHintMessage = nil

        let dt = now - lastWheelTime
        lastWheelTime = now
        updateScrollVelocity(absDelta: abs(rawDeltaY), dtSec: dt, isPrecise: isPreciseTrackpad)

        let signed = signedWheelDelta(rawDeltaY: rawDeltaY)
        if isPreciseTrackpad {
            handleTrackpadFluid(signed: signed, isMomentum: isMomentum, now: now)
        } else {
            handleMouseWheelNotch(signed: signed, shiftHeld: shiftHeld, now: now)
        }
    }

    private func updateScrollVelocity(absDelta: Double, dtSec: Double, isPrecise: Bool) {
        if dtSec > 0.30 {
            scrollVelocity = 0.08
            return
        }
        let normScale = isPrecise ? 1800.0 : 120.0
        let inst = min(1.0, (absDelta / max(0.012, dtSec)) / normScale)
        scrollVelocity = scrollVelocity * 0.62 + inst * 0.38
    }

    public func computeAdaptiveDwellSec() -> Double {
        let extra = pow(min(1.0, scrollVelocity), 1.15) * (Self.maxDetentDwellSec - Self.baseDetentDwellSec)
        return Self.baseDetentDwellSec + extra
    }

    private func emitWheelScrollTick(dir: Int, subtle: Bool, now: Double) {
        let curMin = isStopwatch ? Self.maxMinutes : max(1, Int(round(remainingSeconds / 60.0)))
        let scaleIdx = computeHarmonicScaleIdx(minuteVal: curMin, dir: dir, now: now)
        emit(.toothTick(dir: dir, subtle: subtle, scaleIdx: scaleIdx))
    }

    private func accumulateTrackpadScrollTick(signed: Double, dir: Int, now: Double) {
        tpScrollAudioAccum += signed
        let pxPerTick = 18.0
        if abs(tpScrollAudioAccum) >= pxPerTick {
            let steps = Int(abs(tpScrollAudioAccum) / pxPerTick)
            tpScrollAudioAccum -= Double(steps) * pxPerTick * (tpScrollAudioAccum >= 0 ? 1.0 : -1.0)
            emitWheelScrollTick(dir: dir, subtle: true, now: now)
            emit(.hapticTick)
        }
    }

    private func handleMouseWheelNotch(signed: Double, shiftHeld: Bool, now: Double) {
        let dir = signed > 0 ? 1 : -1

        if shiftHeld {
            enterAdjustingMode(snapshotIfActive: true)
            let dets = detentMinutes + [Self.maxMinutes + 1] // 61 = ∞ Stopwatch always largest!
            let cur = isStopwatch ? (Self.maxMinutes + 1) : max(1, Int(round(remainingSeconds / 60.0)))
            let target: Int
            if dir > 0 {
                target = dets.first(where: { $0 > cur }) ?? (Self.maxMinutes + 1)
            } else {
                target = dets.last(where: { $0 < cur }) ?? dets.first ?? 5
            }
            commitMinuteValue(target, dir: dir, subtleSound: false, now: now)
            return
        }

        // Running (Locked) guard: 1st notch recoils visually, 2nd deliberate notch unlocks —
        // EVERY wheel notch still plays the real scroll-wheel tick sound!
        if mode == .running {
            if let prev = mouseLockResist, prev.dir == dir, (now - prev.time) <= Self.mouseBreakoutWindowSec {
                mouseLockResist = nil
                clearScrollStrain()
                enterAdjustingMode(snapshotIfActive: true)
                emitWheelScrollTick(dir: dir, subtle: false, now: now)
                emit(.hapticLevelChange)
                scheduleAutoEngage(now: now)
                return
            }
            mouseLockResist = (dir, now)
            emitWheelScrollTick(dir: dir, subtle: false, now: now)
            emit(.hapticLevelChange)
            targetStrainZ = Double(dir) * 5.2
            showTension(0.5, now: now, decayAfter: 0.22)
            showLockHint("LOCKED · 再拨一格破锁微调", now: now)
            return
        }

        enterAdjustingMode(snapshotIfActive: true)
        let cur = isStopwatch ? (Self.maxMinutes + 1) : max(1, Int(round(remainingSeconds / 60.0)))
        let onDetent = isStopwatch || detentMinutes.contains(cur)

        if onDetent {
            if now < mouseDwellUntil {
                emitWheelScrollTick(dir: dir, subtle: false, now: now)
                emit(.hapticTick)
                targetStrainZ = Double(dir) * 4.4
                showTension(0.45, now: now, decayAfter: 0.20)
                scheduleAutoEngage(now: now)
                return
            }
            if let prev = mouseDetentResist, prev.min == cur, prev.dir == dir, (now - prev.time) <= Self.mouseBreakoutWindowSec {
                mouseDetentResist = nil
                clearScrollStrain()
                commitMinuteValue(cur + dir, dir: dir, subtleSound: false, now: now)
                return
            }
            mouseDetentResist = (cur, dir, now)
            emitWheelScrollTick(dir: dir, subtle: false, now: now)
            emit(.hapticTick)
            targetStrainZ = Double(dir) * 5.2
            showTension(0.60, now: now, decayAfter: 0.36)
            scheduleAutoEngage(now: now)
            return
        }

        mouseDetentResist = nil
        commitMinuteValue(cur + dir, dir: dir, subtleSound: false, now: now)
    }

    private func handleTrackpadFluid(signed rawSigned: Double, isMomentum: Bool, now: Double) {
        let signed = max(-55.0, min(55.0, rawSigned))
        let dir = signed > 0 ? 1 : -1

        // Filter tiny opposite-sign finger lift-off micro-jitter
        if lastWheelDir != 0 && dir != lastWheelDir && abs(signed) < 2.4 && (now - lastWheelDirTime) < 0.12 {
            return
        }
        if abs(signed) >= 2.4 {
            lastWheelDir = dir
            lastWheelDirTime = now
        }

        // Inertia after lifting fingers never wakes non-adjusting modes or pushes the running lock bar
        if mode != .adjusting && isMomentum {
            return
        }

        // Running (Locked) elastic deflection under fingers — scroll sound ALWAYS follows finger scrolling!
        if mode == .running {
            tpLockPushAccum += signed
            let wakeThreshold = 66.0
            let ratio = min(1.0, abs(tpLockPushAccum) / wakeThreshold)
            let sign = tpLockPushAccum >= 0 ? 1.0 : -1.0
            targetStrainZ = sign * ratio * 5.2
            targetRatchetVisualAngle = sign * ratio * 8.0
            showTension(ratio, now: now, decayAfter: 0.22)

            if abs(tpLockPushAccum) < wakeThreshold {
                accumulateTrackpadScrollTick(signed: signed, dir: dir, now: now)
                return
            }
            clearScrollStrain()
            enterAdjustingMode(snapshotIfActive: true)
            // Bypass detent resistance on the starting minute so unlocking only runs the tension bar once.
            tpBypassDetentSlot = isStopwatch ? (Self.maxMinutes + 1) : max(1, Int(round(remainingSeconds / 60.0)))
            emitWheelScrollTick(dir: dir, subtle: true, now: now)
            emit(.hapticLevelChange)
            scheduleAutoEngage(now: now)
            return
        }

        enterAdjustingMode(snapshotIfActive: true)
        let curInt = isStopwatch ? (Self.maxMinutes + 1) : max(1, Int(round(remainingSeconds / 60.0)))
        let onDetent = (isStopwatch || detentMinutes.contains(curInt)) && (tpBypassDetentSlot != curInt)

        // Momentum glides freely between detents and stops cleanly on a detent without running the tension bar.
        if onDetent && isMomentum {
            return
        }

        // Pushing into an impassable boundary (above ∞ or below 1m) never loops the escape progress bar.
        let atBlockedBoundary = (curInt >= Self.maxMinutes + 1 && dir > 0) || (curInt <= Self.minMinutes && dir < 0)
        if onDetent && atBlockedBoundary {
            if isTensionVisible { isTensionVisible = false }
            if tensionRatio != 0 { tensionRatio = 0 }
            tpDetentEscapeAccum = 0
            tpDwellBaseRatio = 0
            targetStrainZ = Double(dir) * 3.2
            strainDecayDeadline = now + 0.12
            accumulateTrackpadScrollTick(signed: signed, dir: dir, now: now)
            scheduleAutoEngage(now: now)
            return
        }

        // Velocity-adaptive detent dwell (0% -> 40%), continuing seamlessly into escape (40% -> 100%).
        if onDetent && now < tpDwellUntil {
            let dwellSpan = max(0.01, tpDwellDuration > 0 ? tpDwellDuration : Self.baseDetentDwellSec)
            let dwellFrac = max(0.0, min(1.0, 1.0 - (tpDwellUntil - now) / dwellSpan))
            let ratio = max(tpDwellBaseRatio, dwellFrac * 0.40)
            tpDwellBaseRatio = ratio
            targetStrainZ = Double(dir) * (1.2 + ratio * 3.8)
            targetRatchetVisualAngle = Double(dir) * (1.5 + ratio * 3.5)
            showTension(ratio, now: now, decayAfter: 0.22)
            accumulateTrackpadScrollTick(signed: signed, dir: dir, now: now)
            scheduleAutoEngage(now: now)
            return
        }

        if onDetent {
            let escapeThreshold = 56.0
            tpDetentEscapeAccum += signed
            let escFrac = min(1.0, abs(tpDetentEscapeAccum) / escapeThreshold)
            let ratio = tpDwellBaseRatio + (1.0 - tpDwellBaseRatio) * escFrac
            let sign = tpDetentEscapeAccum >= 0 ? 1.0 : -1.0
            targetStrainZ = sign * ratio * 5.0
            targetRatchetVisualAngle = sign * ratio * 4.8
            showTension(ratio, now: now, decayAfter: 0.22)

            if abs(tpDetentEscapeAccum) >= escapeThreshold {
                let escDir = tpDetentEscapeAccum >= 0 ? 1 : -1
                clearScrollStrain()
                commitMinuteValue(curInt + escDir, dir: escDir, subtleSound: true, now: now)
            } else {
                accumulateTrackpadScrollTick(signed: signed, dir: dir, now: now)
                scheduleAutoEngage(now: now)
            }
            return
        }

        // Smooth 1:1 continuous direct-following between detents (1..60, plus 61 = ∞ Stopwatch!)
        isTensionVisible = false
        tensionRatio = 0
        let pxPerMinute = 22.0
        let prevInt = Int(round(fluidMinutes))
        fluidMinutes = max(Double(Self.minMinutes), min(Double(Self.maxMinutes + 1), fluidMinutes + signed / pxPerMinute))
        let nextInt = Int(round(fluidMinutes))

        targetRatchetVisualAngle = (fluidMinutes - Double(nextInt)) * 6.0

        if nextInt != prevInt {
            tpScrollAudioAccum = 0
            let stepDir = nextInt > prevInt ? 1 : -1
            let target = prevInt + stepDir
            fluidMinutes = Double(target)
            if target > Self.maxMinutes || detentMinutes.contains(target) {
                targetRatchetVisualAngle = 0
            }
            commitMinuteValue(target, dir: stepDir, subtleSound: true, now: now)
        } else {
            let atLowerBound = fluidMinutes <= Double(Self.minMinutes) + 0.01 && signed < 0
            let atUpperBound = fluidMinutes >= Double(Self.maxMinutes + 1) - 0.01 && signed > 0
            if atLowerBound || atUpperBound {
                accumulateTrackpadScrollTick(signed: signed, dir: dir, now: now)
            }
            scheduleAutoEngage(now: now)
        }
    }

    // MARK: - Minute Commit & Auto-Engage (with 0.5s Stillness Wait!)
    private func enterAdjustingMode(snapshotIfActive: Bool) {
        guard mode != .adjusting else { return }
        lastDialClickTime = 0
        preDialClickSnapshot = nil
        if snapshotIfActive && (mode == .running || mode == .paused) {
            undoSnapshot = UndoSnapshot(
                mode: mode,
                isStopwatch: isStopwatch,
                totalSeconds: totalSeconds,
                remainingSeconds: remainingSeconds,
                elapsedSeconds: elapsedSeconds,
                zenithFaceIdx: zenithFaceIdx
            )
        } else {
            undoSnapshot = nil
            undoLabel = nil
        }
        if mode == .idle {
            let zMin = bezelPresets[zenithFaceIdx]
            if zMin == 0 {
                isStopwatch = true
                elapsedSeconds = 0
                fluidMinutes = Double(Self.maxMinutes + 1)
            } else {
                isStopwatch = false
                remainingSeconds = Double(zMin * 60)
                totalSeconds = remainingSeconds
                fluidMinutes = Double(zMin)
            }
        } else if isStopwatch {
            fluidMinutes = Double(Self.maxMinutes + 1)
        } else {
            let startMin = max(1, Int(round(remainingSeconds / 60.0)))
            remainingSeconds = Double(startMin * 60)
            totalSeconds = remainingSeconds
            fluidMinutes = Double(startMin)
        }
        mode = .adjusting
    }

    private func computeHarmonicScaleIdx(minuteVal: Int, dir: Int, now: Double) -> Int {
        if (now - lastStepCommitTime) > 0.82 {
            scrollStreak = 0
        } else {
            scrollStreak = max(-3, min(8, scrollStreak + dir))
        }
        lastStepCommitTime = now

        let sorted = sortedKeyGears
        let zoneBase: Int
        if minuteVal <= sorted[0] { zoneBase = 1 }
        else if minuteVal <= sorted[1] { zoneBase = 2 }
        else if minuteVal <= sorted[2] { zoneBase = 3 }
        else { zoneBase = 4 }

        return max(0, min(12, zoneBase + scrollStreak))
    }

    @discardableResult
    public func commitMinuteValue(_ nextMin: Int, dir: Int, subtleSound: Bool, now: Double) -> Bool {
        if mode != .adjusting {
            enterAdjustingMode(snapshotIfActive: true)
        }
        // Value > maxMinutes (61) represents the ∞ Stopwatch slot (always sitting cleanly above 60!)
        let clamped = max(Self.minMinutes, min(Self.maxMinutes + 1, nextMin))
        let prevSlot = isStopwatch ? (Self.maxMinutes + 1) : max(1, Int(round(remainingSeconds / 60.0)))
        if clamped == prevSlot {
            targetStrainZ = Double(dir) * 3.5
            strainDecayDeadline = now + 0.11
            emitWheelScrollTick(dir: dir, subtle: subtleSound, now: now)
            emit(.hapticLevelChange)
            return false
        }

        if clamped > Self.maxMinutes {
            // Entered ∞ Stopwatch slot!
            isStopwatch = true
            elapsedSeconds = 0
            fluidMinutes = Double(Self.maxMinutes + 1)
            let dwell = computeAdaptiveDwellSec()
            tpDwellDuration = dwell
            tpDwellUntil = now + dwell
            tpDwellBaseRatio = 0
            mouseDwellUntil = now + dwell
            tpDetentEscapeAccum = 0
            tpBypassDetentSlot = nil
            scrollStreak = 0
            lastStepCommitTime = now
            if let infIdx = bezelPresets.firstIndex(of: 0) {
                rotateBezelToZenith(faceIdx: infIdx, withSound: false)
            }
            emit(.detentSnap(presetMin: 60))
            emit(.hapticAlignment)
            triggerDigitBump(isDetent: true, now: now)
            scheduleAutoEngage(now: now)
            return true
        }

        isStopwatch = false
        remainingSeconds = Double(clamped * 60)
        totalSeconds = remainingSeconds
        fluidMinutes = Double(clamped)
        if tpBypassDetentSlot != clamped {
            tpBypassDetentSlot = nil
        }

        let isDetent = detentMinutes.contains(clamped)
        let bezelIdx = bezelPresets.firstIndex(of: clamped)

        if isDetent {
            let dwell = computeAdaptiveDwellSec()
            tpDwellDuration = dwell
            tpDwellUntil = now + dwell
            tpDwellBaseRatio = 0
            mouseDwellUntil = now + dwell
            tpDetentEscapeAccum = 0
            tpBypassDetentSlot = nil
            scrollStreak = 0
            lastStepCommitTime = now
            if let idx = bezelIdx {
                rotateBezelToZenith(faceIdx: idx, withSound: false)
            }
            emit(.detentSnap(presetMin: clamped))
            emit(.hapticAlignment)
            triggerDigitBump(isDetent: true, now: now)
        } else {
            let scaleIdx = computeHarmonicScaleIdx(minuteVal: clamped, dir: dir, now: now)
            emit(.toothTick(dir: dir, subtle: subtleSound, scaleIdx: scaleIdx))
            emit(.hapticTick)
            triggerDigitBump(isDetent: false, now: now)
            targetStrainZ = Double(dir) * (motionVariant == .tightAll ? 0.8 : 1.3)
            strainDecayDeadline = now + 0.07
        }

        scheduleAutoEngage(now: now)
        return true
    }

    public func stepMinuteByKeyboard(dir: Int, now: Double) {
        enterAdjustingMode(snapshotIfActive: true)
        let cur = isStopwatch ? (Self.maxMinutes + 1) : max(1, Int(round(remainingSeconds / 60.0)))
        commitMinuteValue(cur + dir, dir: dir, subtleSound: false, now: now)
    }

    private func scheduleAutoEngage(now: Double) {
        engageSweepStartAt = now + Self.engageIdleWaitSec
        engageDeadlineAt = engageSweepStartAt + Self.engageSweepSec
        isLockArcSweeping = false
        lockArcProgress = 0
    }

    public func cancelAutoEngage() {
        engageSweepStartAt = 0
        engageDeadlineAt = 0
        isLockArcSweeping = false
        lockArcProgress = 0
    }

    // MARK: - Bezel Face Rotation & Running-State Double-Click Protection
    public func shortestAngleDelta(faceIdx: Int) -> Double {
        let desired = Double(((-faceIdx * 90) % 360 + 360) % 360)
        let currentMod = (targetShellRollZ.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        var d = desired - currentMod
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }

    public func rotateBezelToZenith(faceIdx: Int, withSound: Bool) {
        guard faceIdx >= 0 && faceIdx < 4 else { return }
        let delta = shortestAngleDelta(faceIdx: faceIdx)
        targetShellRollZ += delta
        let doubleTurn = abs(delta) >= 179
        if motionVariant == .tightAll {
            bounceVelY = (abs(delta) < 1) ? -0.6 : -1.1
        } else {
            bounceVelY = (abs(delta) < 1) ? -1.4 : (doubleTurn ? -2.6 : -2.0)
        }
        zenithFaceIdx = faceIdx
        if withSound {
            emit(.bezelEngage(doubleTurn: doubleTurn, presetMin: bezelPresets[faceIdx]))
            emit(.hapticAlignment)
        }
    }

    public func engageGearMinutes(_ targetMin: Int, explicitFaceIdx: Int? = nil, now: Double) {
        cancelAutoEngage()
        clearScrollStrain()
        lockHintMessage = nil
        lastDialClickTime = 0
        preDialClickSnapshot = nil

        let faceIdx = explicitFaceIdx ?? bezelPresets.firstIndex(of: targetMin)

        if mode == .running || mode == .paused {
            undoSnapshot = UndoSnapshot(
                mode: mode,
                isStopwatch: isStopwatch,
                totalSeconds: totalSeconds,
                remainingSeconds: remainingSeconds,
                elapsedSeconds: elapsedSeconds,
                zenithFaceIdx: zenithFaceIdx
            )
            undoHideAt = now + 4.4
            undoLabel = (targetMin == 0) ? "∞ COUNT UP" : "\(String(format: "%02d", targetMin)):00"
        } else {
            undoSnapshot = nil
            undoLabel = nil
        }

        if targetMin == 0 {
            isStopwatch = true
            elapsedSeconds = 0
            fluidMinutes = Double(Self.maxMinutes + 1)
        } else {
            isStopwatch = false
            totalSeconds = Double(targetMin * 60)
            remainingSeconds = totalSeconds
            fluidMinutes = Double(targetMin)
        }
        mode = .running

        if let idx = faceIdx {
            rotateBezelToZenith(faceIdx: idx, withSound: true)
        } else {
            bounceVelY = motionVariant == .tightAll ? -0.9 : -2.0
            emit(.detentSnap(presetMin: targetMin == 0 ? 60 : targetMin))
            emit(.hapticAlignment)
        }

        triggerDigitBump(isDetent: true, now: now)
        onSettingsChanged?()
    }

    public func handleBezelClick(faceIdx: Int, now: Double) {
        guard faceIdx >= 0 && faceIdx < 4 else { return }
        let targetMin = bezelPresets[faceIdx]

        if mode == .running {
            if let prev = lastLockedBezelClick, prev.faceIdx == faceIdx, (now - prev.time) <= Self.doubleClickWindowSec {
                lastLockedBezelClick = nil
                engageGearMinutes(targetMin, explicitFaceIdx: faceIdx, now: now)
                return
            }

            // First click while locked -> recoil + double-click hint!
            lastLockedBezelClick = (faceIdx, now)
            emit(.lockedRecoil)
            emit(.hapticLevelChange)
            let d = shortestAngleDelta(faceIdx: faceIdx)
            let dir: Double = abs(d) < 0.1 ? 1.0 : (d > 0 ? 1.0 : -1.0)
            targetStrainZ = dir * 6.5
            strainDecayDeadline = now + 0.13
            lockFlashedFaceIdx = faceIdx
            lockFlashClearAt = now + 0.24

            let same = (faceIdx == zenithFaceIdx) && ((targetMin == 0 && isStopwatch) || (targetMin > 0 && !isStopwatch && Int(round(totalSeconds / 60.0)) == targetMin))
            let mStr = (targetMin == 0) ? "∞" : "\(String(format: "%02d", targetMin))M"
            showLockHint(same ? "LOCKED \(mStr) · 双击重开" : "LOCKED · 双击切至 \(mStr)", now: now)
            return
        }

        lastLockedBezelClick = nil
        engageGearMinutes(targetMin, explicitFaceIdx: faceIdx, now: now)
    }

    // MARK: - Top Plunger & Center Push-Clutch (Two-Stage Downstroke -> Upstroke!)
    public func pressClutchDown() {
        guard !isClutchPressed else { return }
        isClutchPressed = true
        targetPressDepth = 1.0
        emit(.keyDown(heavy: true))
        emit(.hapticTick)
    }

    public func cancelClutchPressWithoutToggle() {
        isClutchPressed = false
        targetPressDepth = 0.0
    }

    public func handleDialTap(now: Double) {
        // Double-click center dial -> cleanly switch directly to Live Clock mode!
        if mode != .idle && (now - lastDialClickTime) <= 0.40 {
            lastDialClickTime = 0
            switchToClockMode(now: now)
            return
        }

        // Capture pre-tap snapshot in case a 2nd click turns this into a double-click -> Clock
        if mode == .running || mode == .paused {
            preDialClickSnapshot = UndoSnapshot(
                mode: mode,
                isStopwatch: isStopwatch,
                totalSeconds: totalSeconds,
                remainingSeconds: remainingSeconds,
                elapsedSeconds: elapsedSeconds,
                zenithFaceIdx: zenithFaceIdx
            )
        } else {
            preDialClickSnapshot = nil
        }
        lastDialClickTime = now
        releaseClutchAndToggle(now: now)
    }

    public func switchToClockMode(now: Double) {
        isClutchPressed = false
        targetPressDepth = 0
        cancelAutoEngage()
        clearScrollStrain()
        lockHintMessage = nil

        if let snap = preDialClickSnapshot {
            undoSnapshot = snap
            undoHideAt = now + 4.4
            undoLabel = "CLOCK"
            preDialClickSnapshot = nil
        } else if mode == .running || mode == .paused {
            undoSnapshot = UndoSnapshot(
                mode: mode,
                isStopwatch: isStopwatch,
                totalSeconds: totalSeconds,
                remainingSeconds: remainingSeconds,
                elapsedSeconds: elapsedSeconds,
                zenithFaceIdx: zenithFaceIdx
            )
            undoHideAt = now + 4.4
            undoLabel = "CLOCK"
        }

        idleDisplay = .clock
        mode = .idle
        let zMin = bezelPresets[zenithFaceIdx]
        isStopwatch = (zMin == 0)
        if zMin > 0 {
            totalSeconds = Double(zMin * 60)
            remainingSeconds = totalSeconds
            fluidMinutes = Double(zMin)
        } else {
            elapsedSeconds = 0
            fluidMinutes = Double(Self.maxMinutes + 1)
        }
        emit(.plungerPop)
        emit(.hapticAlignment)
        bounceVelY = -1.6
        onSettingsChanged?()
    }

    public func releaseClutchAndToggle(now: Double) {
        isClutchPressed = false
        targetPressDepth = 0.0
        clearScrollStrain()
        lockHintMessage = nil
        undoSnapshot = nil
        undoLabel = nil

        switch mode {
        case .done:
            mode = .idle
            let zMin = bezelPresets[zenithFaceIdx]
            isStopwatch = (zMin == 0)
            if zMin > 0 {
                totalSeconds = Double(zMin * 60)
                remainingSeconds = totalSeconds
                fluidMinutes = Double(zMin)
            } else {
                elapsedSeconds = 0
                fluidMinutes = Double(Self.maxMinutes + 1)
            }
            emit(.plungerPop)
            emit(.hapticTick)
            bounceVelY = -1.8
        case .adjusting:
            cancelAutoEngage()
            if !isStopwatch {
                let finalMin = max(Self.minMinutes, min(Self.maxMinutes, Int(round(remainingSeconds / 60.0))))
                totalSeconds = Double(finalMin * 60)
                remainingSeconds = totalSeconds
            }
            mode = .running
            emit(.plungerPop)
            emit(.hapticAlignment)
            bounceVelY = -1.6
        case .idle:
            let zMin = bezelPresets[zenithFaceIdx]
            if zMin == 0 {
                isStopwatch = true
                elapsedSeconds = 0
                fluidMinutes = Double(Self.maxMinutes + 1)
            } else {
                isStopwatch = false
                totalSeconds = Double(zMin * 60)
                remainingSeconds = totalSeconds
                fluidMinutes = Double(zMin)
            }
            mode = .running
            emit(.plungerPop)
            emit(.hapticAlignment)
            bounceVelY = -1.8
        case .running:
            // Plunge top mechanical locking pin DOWN into housing to pause!
            mode = .paused
            emit(.plungerInsert)
            emit(.hapticLevelChange)
            bounceVelY = 2.6
        case .paused:
            // Spring-eject top plunger UP to resume!
            mode = .running
            emit(.plungerPop)
            emit(.hapticAlignment)
            bounceVelY = -2.2
        }
        onSettingsChanged?()
    }

    // MARK: - Keyboard 1-4 Physical Keycap Downstroke / Upstroke
    public func keyGearDown(index: Int, now: Double) {
        guard index >= 0 && index < 4 else { return }
        guard !pressedKeyIndices.contains(index) else { return }
        pressedKeyIndices.insert(index)
        emit(.keyDown(heavy: false))
        emit(.hapticTick)

        let targetMin = sortedKeyGears[index]
        let curMin = Int(round(totalSeconds / 60.0))
        let alreadyOnTarget = (targetMin == 0 && isStopwatch) || (targetMin > 0 && !isStopwatch && curMin == targetMin)
        if mode == .running && alreadyOnTarget {
            bounceVelY = -1.8
            triggerDigitBump(isDetent: true, now: now)
        } else {
            engageGearMinutes(targetMin, now: now)
        }
    }

    public func keyGearUp(index: Int) {
        guard pressedKeyIndices.remove(index) != nil else { return }
        emit(.keyUp(heavy: false))
    }

    public func releaseAllHeldKeys() {
        pressedKeyIndices.removeAll()
        isClutchPressed = false
        targetPressDepth = 0
    }

    // MARK: - Undo & Utility Actions
    public func performUndo() {
        guard let snap = undoSnapshot else { return }
        cancelAutoEngage()
        clearScrollStrain()
        lockHintMessage = nil
        lastDialClickTime = 0
        preDialClickSnapshot = nil
        undoSnapshot = nil
        undoLabel = nil

        mode = snap.mode
        isStopwatch = snap.isStopwatch
        totalSeconds = snap.totalSeconds
        remainingSeconds = snap.remainingSeconds
        elapsedSeconds = snap.elapsedSeconds
        fluidMinutes = isStopwatch ? Double(Self.maxMinutes + 1) : max(1, snap.remainingSeconds / 60.0)
        rotateBezelToZenith(faceIdx: snap.zenithFaceIdx, withSound: false)
        emit(.keyUp(heavy: true))
        emit(.hapticTick)
        onSettingsChanged?()
    }

    public func returnToNeutral() {
        cancelAutoEngage()
        clearScrollStrain()
        lockHintMessage = nil
        lastDialClickTime = 0
        preDialClickSnapshot = nil
        undoSnapshot = nil
        undoLabel = nil
        mode = .idle
        let zMin = bezelPresets[zenithFaceIdx]
        isStopwatch = (zMin == 0)
        if zMin > 0 {
            totalSeconds = Double(zMin * 60)
            remainingSeconds = totalSeconds
        } else {
            elapsedSeconds = 0
        }
        emit(.plungerPop)
        onSettingsChanged?()
    }

    public func triggerTest4Seconds() {
        cancelAutoEngage()
        clearScrollStrain()
        lockHintMessage = nil
        undoSnapshot = nil
        undoLabel = nil
        isStopwatch = false
        let shortFaceIdx = bezelPresets.enumerated().filter { $0.element > 0 }.min(by: { $0.element < $1.element })?.offset ?? 2
        let mins = max(1, bezelPresets[shortFaceIdx])
        totalSeconds = Double(mins * 60)
        remainingSeconds = 4.0
        mode = .running
        rotateBezelToZenith(faceIdx: shortFaceIdx, withSound: false)
        emit(.toothTick(dir: 1, subtle: false, scaleIdx: 4))
    }

    // MARK: - Frame Step (Demand-Driven 120Hz Physics / 1Hz Calm / Occlusion-Paused Math)
    public func stepFrame(dt rawDt: Double, now: Double, nowDate: Date = Date()) {
        let clockDt = max(0.0, min(60.0, rawDt))
        let dt = min(0.05, max(0.001, rawDt))

        // 1. Countdown OR Stopwatch progression (ALWAYS runs accurately, even when desktop render is paused!)
        if mode == .running {
            if isStopwatch {
                liveElapsedSeconds += clockDt
                if !isRenderPaused && Int(floor(liveElapsedSeconds + 1e-6)) != Int(floor(elapsedSeconds + 1e-6)) {
                    elapsedSeconds = liveElapsedSeconds
                }
            } else {
                liveRemainingSeconds = max(0, liveRemainingSeconds - clockDt)
                if liveRemainingSeconds <= 0 {
                    liveRemainingSeconds = 0
                    if !isRenderPaused || remainingSeconds != 0 {
                        remainingSeconds = 0
                    }
                    mode = .done
                    clearScrollStrain()
                    emit(.alarmComplete)
                    emit(.hapticAlignment)
                    if !isRenderPaused {
                        bounceVelY = -4.2
                        onWakeHighRefresh?()
                    }
                    onSettingsChanged?()
                } else if !isRenderPaused && Int(ceil(liveRemainingSeconds)) != Int(ceil(remainingSeconds)) {
                    remainingSeconds = liveRemainingSeconds
                }
            }
        }

        // 2. Auto-engage 0.5s stillness wait -> 0.72s sweep (commits even if occluded!)
        if mode == .adjusting && engageDeadlineAt > 0 {
            if now >= engageDeadlineAt {
                if isStopwatch {
                    elapsedSeconds = 0
                    fluidMinutes = Double(Self.maxMinutes + 1)
                } else {
                    let finalMin = max(Self.minMinutes, min(Self.maxMinutes, Int(round(liveRemainingSeconds / 60.0))))
                    totalSeconds = Double(finalMin * 60)
                    remainingSeconds = totalSeconds
                    fluidMinutes = Double(finalMin)
                }
                mode = .running
                cancelAutoEngage()
                clearScrollStrain()
                emit(.clutchLock)
                emit(.hapticAlignment)
                if undoSnapshot != nil {
                    undoHideAt = now + 4.4
                    undoLabel = isStopwatch ? "∞ COUNT UP" : "\(String(format: "%02d", Int(round(totalSeconds / 60.0)))):00"
                }
                onSettingsChanged?()
            } else if !isRenderPaused {
                if now >= engageSweepStartAt {
                    if !isLockArcSweeping { isLockArcSweeping = true }
                    let nextProg = min(1.0, (now - engageSweepStartAt) / Self.engageSweepSec)
                    if abs(lockArcProgress - nextProg) > 0.002 { lockArcProgress = nextProg }
                } else {
                    if isLockArcSweeping { isLockArcSweeping = false }
                    if lockArcProgress != 0 { lockArcProgress = 0 }
                }
            }
        }

        // 3. Time-based automatic cleanup of transient state
        if undoHideAt > 0 && now >= undoHideAt {
            undoHideAt = 0
            undoSnapshot = nil
            undoLabel = nil
        }

        // Wallpaper-style occlusion pause: STOP all wall-clock UI publishing & physics springs when hidden!
        if isRenderPaused {
            return
        }

        // 4. Wall clock update (only mutates @Published when displayed time actually changes!)
        if now - lastWallClockRefresh >= 0.5 {
            lastWallClockRefresh = now
            refreshWallClock(nowDate: nowDate)
        }

        if strainDecayDeadline > 0 && now >= strainDecayDeadline {
            strainDecayDeadline = 0
            targetStrainZ = 0
            targetRatchetVisualAngle = 0
            if isTensionVisible { isTensionVisible = false }
            if tensionRatio != 0 { tensionRatio = 0 }
            tpDetentEscapeAccum = 0
            tpDwellBaseRatio = 0
            tpDwellDuration = 0
            tpLockPushAccum = 0
        }
        if lockHintHideAt > 0 && now >= lockHintHideAt {
            lockHintHideAt = 0
            if lockHintMessage != nil { lockHintMessage = nil }
        }
        if lockFlashClearAt > 0 && now >= lockFlashClearAt {
            lockFlashClearAt = 0
            if lockFlashedFaceIdx != nil { lockFlashedFaceIdx = nil }
        }
        if digitBumpClearAt > 0 && now >= digitBumpClearAt {
            digitBumpClearAt = 0
            if digitBumpState != 0 { digitBumpState = 0 }
        }

        // 5. Smooth Mechanical Springs — ONLY mutate @Published when value actually moves (ZERO idle redraws!)
        let smoothTowards: (inout Double, Double, Double, Double) -> Void = { current, target, factor, snapEps in
            let diff = target - current
            if abs(diff) <= snapEps {
                if current != target { current = target }
                return
            }
            let k = 1.0 - pow(max(0.001, 1.0 - factor), dt * 60.0)
            let next = current + diff * min(1.0, k)
            current = abs(target - next) <= snapEps ? target : next
        }

        smoothTowards(&dragSwayZ, targetDragSwayZ, 0.28, 0.015)
        smoothTowards(&dragLift, targetDragLift, 0.28, 0.004)
        smoothTowards(&strainZ, targetStrainZ, 0.36, 0.015)
        smoothTowards(&pressDepth, targetPressDepth, 0.46, 0.004)
        smoothTowards(&ratchetVisualAngle, targetRatchetVisualAngle, 0.38, 0.015)

        // Motion Variant A (Tight All) vs Variant B (Steady Text, Weighted Outer)
        if abs(targetShellRollZ - shellRollZ) > 0.001 || abs(shellVelZ) > 0.001 {
            let stiffness: Double = (motionVariant == .tightAll) ? 920.0 : 360.0
            let damping: Double   = (motionVariant == .tightAll) ? 58.0  : 22.0
            let rForce = (targetShellRollZ - shellRollZ) * stiffness
            shellVelZ = (shellVelZ + rForce * dt) * exp(-damping * dt)
            let nextRoll = shellRollZ + shellVelZ * dt
            if abs(targetShellRollZ - nextRoll) < 0.08 && abs(shellVelZ) < 0.4 {
                if shellRollZ != targetShellRollZ { shellRollZ = targetShellRollZ }
                shellVelZ = 0
            } else {
                shellRollZ = nextRoll
            }
            let nextCounter = -shellRollZ
            if screenCounterZ != nextCounter { screenCounterZ = nextCounter }
        }

        // Crisp vertical micro-rebound
        if abs(bounceY) > 0.001 || abs(bounceVelY) > 0.001 {
            let bForce = (0 - bounceY) * 460.0
            bounceVelY = (bounceVelY + bForce * dt) * exp(-36.0 * dt)
            let nextBounce = bounceY + bounceVelY * dt
            if abs(nextBounce) < 0.05 && abs(bounceVelY) < 0.2 {
                if bounceY != 0 { bounceY = 0 }
                bounceVelY = 0
            } else {
                bounceY = nextBounce
            }
        }

        if abs(targetDrawerCollapseProgress - drawerCollapseProgress) > 0.0005 || abs(drawerCollapseVel) > 0.005 {
            let isOpening = targetDrawerCollapseProgress < drawerCollapseProgress
            let stiffness: Double = isOpening ? 520.0 : 380.0
            let damping: Double = isOpening ? 44.0 : 38.0
            let force = (targetDrawerCollapseProgress - drawerCollapseProgress) * stiffness
            drawerCollapseVel = (drawerCollapseVel + force * dt) * exp(-damping * dt)
            let rawNext = drawerCollapseProgress + drawerCollapseVel * dt
            let next = max(0.0, min(1.0, rawNext))
            if abs(targetDrawerCollapseProgress - next) < 0.002 && abs(drawerCollapseVel) < 0.02 {
                if drawerCollapseProgress != targetDrawerCollapseProgress {
                    drawerCollapseProgress = targetDrawerCollapseProgress
                }
                drawerCollapseVel = 0
            } else {
                drawerCollapseProgress = next
            }
        }
    }

    // MARK: - Internal Helpers
    public func clearScrollStrain() {
        strainDecayDeadline = 0
        targetStrainZ = 0
        targetRatchetVisualAngle = 0
        tpDetentEscapeAccum = 0
        tpDwellBaseRatio = 0
        tpDwellDuration = 0
        tpLockPushAccum = 0
        tpScrollAudioAccum = 0
        tpBypassDetentSlot = nil
        mouseDetentResist = nil
        mouseLockResist = nil
        if isTensionVisible { isTensionVisible = false }
        if tensionRatio != 0 { tensionRatio = 0 }
    }

    private func showTension(_ ratio: Double, now: Double, decayAfter: Double) {
        if !isTensionVisible { isTensionVisible = true }
        let clamped = max(0, min(1, ratio))
        if abs(tensionRatio - clamped) > 0.005 { tensionRatio = clamped }
        strainDecayDeadline = now + decayAfter
        wakeHighRefresh()
    }

    private func showLockHint(_ msg: String, now: Double) {
        lockHintMessage = msg
        lockHintHideAt = now + 2.2
    }

    private func triggerDigitBump(isDetent: Bool, now: Double) {
        digitBumpState = isDetent ? 2 : 1
        digitBumpClearAt = now + 0.14
        wakeHighRefresh()
    }

    private func refreshWallClock(nowDate: Date) {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: nowDate)
        let h = comps.hour ?? 0
        let m = comps.minute ?? 0
        let s = comps.second ?? 0
        if wallHour != h { wallHour = h }
        if wallMinute != m { wallMinute = m }
        // Only publish wallSecond when the clock face is actually showing the live second tick/colon!
        if mode == .idle && idleDisplay == .clock && wallSecond != s {
            wallSecond = s
        }
    }

    private func emit(_ effect: EngineEffect) {
        onEffect?(effect)
        wakeHighRefresh()
    }
}
