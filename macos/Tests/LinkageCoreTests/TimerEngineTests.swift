import Foundation
import LinkageCore

@main
struct LinkageCoreSelfTest {
    static var passed = 0
    static var failed = 0

    static func expect(_ cond: Bool, _ msg: String, file: String = #fileID, line: Int = #line) {
        if cond {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [\(file):\(line)] \(msg)\n", stderr)
        }
    }

    static func main() {
        // 1. Unified scroll direction across mouse & trackpad
        do {
            let engine = TimerEngine()
            expect(engine.signedWheelDelta(rawDeltaY: -10) < 0, "standard negative deltaY -> negative")
            expect(engine.signedWheelDelta(rawDeltaY: 10) > 0, "standard positive deltaY -> positive")
            engine.wheelInverted = true
            expect(engine.signedWheelDelta(rawDeltaY: -10) > 0, "inverted negative deltaY -> positive")
            expect(engine.signedWheelDelta(rawDeltaY: 10) < 0, "inverted positive deltaY -> negative")
        }

        // 2. Running bezel click requires double-click and supports undo
        do {
            let engine = TimerEngine()
            var effects: [EngineEffect] = []
            engine.onEffect = { effects.append($0) }

            engine.handleBezelClick(faceIdx: 0, now: 1.0)
            expect(engine.mode == .running, "neutral single click starts timer")
            expect(engine.totalSeconds == 30 * 60, "face 0 starts 30m")

            effects.removeAll()
            engine.handleBezelClick(faceIdx: 1, now: 2.0)
            expect(engine.mode == .running && engine.totalSeconds == 30 * 60, "running single click must not interrupt")
            expect(effects.contains(.lockedRecoil), "running single click emits lockedRecoil")
            expect(engine.lockHintMessage != nil, "running single click shows lock hint")

            engine.handleBezelClick(faceIdx: 1, now: 2.25)
            expect(engine.mode == .running && engine.totalSeconds == 60 * 60, "double click unlocks and starts 60m")
            expect(engine.zenithFaceIdx == 1, "zenith face updated to 1")
            expect(engine.undoSnapshot != nil, "undo snapshot captured")

            engine.performUndo()
            expect(engine.mode == .running && engine.totalSeconds == 30 * 60 && engine.zenithFaceIdx == 0, "undo restores 30m running state")
        }

        // 3. Detents strictly limited to four explicit bezel presets
        do {
            let engine = TimerEngine()
            expect(engine.detentMinutes == [5, 15, 30, 60], "default detents strictly 5/15/30/60")
            expect(!engine.detentMinutes.contains(28), "arbitrary minute 28 is never a detent")

            engine.updateCustomPreset(faceIdx: 0, minutes: 20)
            engine.updateCustomPreset(faceIdx: 1, minutes: 50)
            engine.updateCustomPreset(faceIdx: 2, minutes: 10)
            engine.updateCustomPreset(faceIdx: 3, minutes: 40)
            expect(engine.detentMinutes == [10, 20, 40, 50], "custom detents synced")
            expect(engine.sortedKeyGears == [10, 20, 40, 50], "keys 1-4 sorted ascending")
        }

        // 4. 0.5s stillness wait before lock arc sweep & strain reset on auto-engage
        do {
            let engine = TimerEngine()
            engine.stepMinuteByKeyboard(dir: -1, now: 1.0)
            expect(engine.mode == .adjusting && engine.remainingSeconds == 29 * 60, "entered adjusting 29m")

            engine.stepFrame(dt: 0.016, now: 1.35)
            expect(!engine.isLockArcSweeping && engine.lockArcProgress == 0, "lock arc hidden during 0.5s stillness wait")

            engine.stepFrame(dt: 0.016, now: 1.75)
            expect(engine.isLockArcSweeping && engine.lockArcProgress > 0.2, "lock arc sweeping after 0.5s")

            engine.stepFrame(dt: 0.016, now: 2.30)
            expect(engine.mode == .running, "auto-engaged after 0.50 + 0.72s")
            expect(!engine.isTensionVisible && engine.targetStrainZ == 0 && !engine.isLockArcSweeping, "strain/tension cleanly cleared on auto-engage")
        }

        // 5. Top plunger pause/resume & persistence elapsed-time catch-up
        do {
            let engine = TimerEngine()
            engine.engageGearMinutes(15, now: 1.0)
            expect(engine.mode == .running, "15m running")

            engine.pressClutchDown()
            expect(engine.isClutchPressed, "plunger depressed on downstroke")
            engine.releaseClutchAndToggle(now: 1.1)
            expect(engine.mode == .paused, "plunger inserted -> paused")

            engine.pressClutchDown()
            engine.releaseClutchAndToggle(now: 1.2)
            expect(engine.mode == .running, "plunger popped -> resumed")

            var snap = engine.exportSettings(windowOrigin: (100, 200))
            snap.savedAtEpoch = 1000.0
            let restored = TimerEngine()
            restored.applySettings(snap, nowEpoch: 1120.0)
            expect(restored.mode == .running && abs(restored.remainingSeconds - 13 * 60) < 0.5, "persistence catches up 120s elapsed")
        }

        // 6. Velocity-adaptive detent dwell (base >= 0.2s, scales up with speed)
        do {
            let engine = TimerEngine()
            let calmDwell = engine.computeAdaptiveDwellSec()
            expect(calmDwell >= 0.20 && calmDwell <= 0.25, "calm dwell near 0.20s (got \(calmDwell))")
            for i in 0..<6 {
                engine.handleScroll(rawDeltaY: 45, isPreciseTrackpad: true, shiftHeld: false, now: 10.0 + Double(i) * 0.016)
            }
            let fastDwell = engine.computeAdaptiveDwellSec()
            expect(fastDwell > calmDwell && fastDwell <= 0.44, "fast flick extends dwell up to 0.44s (got \(fastDwell))")
        }

        // 7. Single-click center dial pauses; double-click center dial switches cleanly to Clock with Undo!
        do {
            let engine = TimerEngine()
            engine.engageGearMinutes(30, now: 1.0)
            expect(engine.mode == .running, "30m running")

            // Single tap -> paused immediately
            engine.handleDialTap(now: 2.0)
            expect(engine.mode == .paused, "single dial tap pauses")

            // Second tap within 0.4s -> switches to Live Clock mode with Undo snapshot!
            engine.handleDialTap(now: 2.22)
            expect(engine.mode == .idle && engine.idleDisplay == .clock, "double dial tap switches to Clock mode")
            expect(engine.undoSnapshot != nil, "undo snapshot preserved for accidental double tap")

            // Undo restores running 30m
            engine.performUndo()
            expect(engine.mode == .running && engine.totalSeconds == 30 * 60, "undo restores previous running timer")
        }

        // 8. Stopwatch: scrolling past 60 enters ∞ count-up, counts forward, pauses, persists & supports custom 0=∞ edge!
        do {
            let engine = TimerEngine()
            engine.commitMinuteValue(60, dir: 1, subtleSound: false, now: 1.0)
            engine.commitMinuteValue(61, dir: 1, subtleSound: false, now: 1.2)
            expect(engine.isStopwatch && engine.mode == .adjusting, "scrolling past 60 enters ∞ stopwatch adjusting")

            // Step past 0.50 + 0.72s to auto-engage stopwatch
            engine.stepFrame(dt: 0.016, now: 2.50)
            expect(engine.mode == .running && engine.isStopwatch, "stopwatch auto-engages into running")

            // Advance 3 seconds forward
            for i in 1...60 {
                engine.stepFrame(dt: 0.05, now: 2.50 + Double(i) * 0.05)
            }
            expect(engine.elapsedSeconds >= 2.95, "stopwatch counts forward (got \(engine.elapsedSeconds))")
            expect(engine.formattedStopwatch(3665) == "01:01", "stopwatch formats >= 1h cleanly as HH:MM")

            // Custom edge 0 -> ∞ always sorts largest in sortedKeyGears
            engine.updateCustomPreset(faceIdx: 1, minutes: 0)
            expect(engine.sortedKeyGears.last == 0, "custom ∞ preset sorts last (largest)")

            // Persistence catch-up while stopwatch running
            var snap = engine.exportSettings()
            snap.savedAtEpoch = 2000.0
            let restored = TimerEngine()
            restored.applySettings(snap, nowEpoch: 2045.0)
            expect(restored.isStopwatch && restored.mode == .running && restored.elapsedSeconds >= 47.9, "stopwatch catches up elapsed seconds across restart")
        }

        // 9. Scroll-wheel audio ALWAYS follows wheel/trackpad scrolling even when locked or held in a detent!
        do {
            let engine = TimerEngine()
            var effects: [EngineEffect] = []
            engine.onEffect = { effects.append($0) }
            let hasToothTick: () -> Bool = {
                effects.contains {
                    if case .toothTick = $0 { return true }
                    return false
                }
            }

            // (a) Running lock guard: mouse wheel notch still plays scroll toothTick
            engine.engageGearMinutes(15, now: 1.0)
            effects.removeAll()
            engine.handleScroll(rawDeltaY: 10, isPreciseTrackpad: false, shiftHeld: false, now: 2.0)
            expect(engine.mode == .running && hasToothTick(), "locked running mouse scroll still plays toothTick")

            // (b) Running lock guard: trackpad push still plays scroll toothTick before waking
            effects.removeAll()
            engine.handleScroll(rawDeltaY: 20, isPreciseTrackpad: true, shiftHeld: false, now: 2.1)
            expect(engine.mode == .running && hasToothTick(), "locked running trackpad scroll still plays toothTick")

            // (c) Preset detent hold (DETENT 15M): scrolling during dwell & escape pull still plays toothTick
            engine.commitMinuteValue(15, dir: 1, subtleSound: false, now: 5.0)
            effects.removeAll()
            engine.handleScroll(rawDeltaY: 10, isPreciseTrackpad: false, shiftHeld: false, now: 5.05) // inside 0.2s dwell
            expect(hasToothTick(), "mouse scroll inside detent dwell still plays toothTick")

            effects.removeAll()
            engine.handleScroll(rawDeltaY: 22, isPreciseTrackpad: true, shiftHeld: false, now: 5.10) // inside dwell on trackpad
            expect(hasToothTick(), "trackpad scroll inside detent dwell still plays toothTick")

            // (d) Boundary clamping (scrolling down at 01): still plays toothTick
            engine.commitMinuteValue(1, dir: -1, subtleSound: false, now: 6.0)
            effects.removeAll()
            engine.commitMinuteValue(0, dir: -1, subtleSound: false, now: 6.1)
            expect(hasToothTick(), "boundary-clamped scroll still plays toothTick")
        }

        // 10. Wallpaper-style occlusion render pause & demand-driven 120Hz -> 1Hz auto-throttle
        do {
            let engine = TimerEngine()
            var objectChangeCount = 0
            let cancellable = engine.objectWillChange.sink { _ in objectChangeCount += 1 }
            _ = cancellable

            engine.engageGearMinutes(5, now: 1.0) // 300s running
            expect(engine.needsHighRefresh, "needsHighRefresh true during bezel rotation spring")

            // Settle springs over 1.2s at 60Hz
            for i in 1...72 {
                engine.stepFrame(dt: 1.0 / 60.0, now: 1.0 + Double(i) / 60.0)
            }
            expect(!engine.needsHighRefresh, "needsHighRefresh drops to false once springs rest")

            // Pause desktop rendering (occluded behind working apps)
            engine.setRenderPaused(true, now: 3.0)
            objectChangeCount = 0

            // Step 5 full 1Hz ticks while occluded -> ZERO @Published mutations, live menu bar!
            for s in 1...5 {
                engine.stepFrame(dt: 1.0, now: 3.0 + Double(s))
            }
            expect(objectChangeCount == 0, "0 SwiftUI objectWillChange emissions while desktop render paused (got \(objectChangeCount))")
            expect(engine.menuBarTitle == "● 04:54", "menu bar title stays live while occluded (got \(engine.menuBarTitle))")

            // Uncover desktop -> immediately flushes exact live time to dial!
            engine.setRenderPaused(false, now: 9.0)
            expect(objectChangeCount > 0, "uncovering flushes live state to dial")
            expect(engine.formattedMMSS(engine.remainingSeconds) == "04:54", "dial immediately shows exact time on wake (got \(engine.formattedMMSS(engine.remainingSeconds)))")
        }

        print("LinkageCoreTests: \(passed) passed, \(failed) failed")
        if failed > 0 { exit(1) }
    }
}
