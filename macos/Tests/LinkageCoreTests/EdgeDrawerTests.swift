import Foundation
import LinkageCore

enum EdgeDrawerTests {
    private static let primary = ScreenBounds(
        frame: EdgeRect(minX: 0, minY: 0, width: 1470, height: 956),
        visibleFrame: EdgeRect(minX: 0, minY: 0, width: 1470, height: 923)
    )
    private static let screens = [primary]
    private static let preset = WidgetSizePreset.medium

    static func expect(_ cond: Bool, _ msg: String, file: String = #fileID, line: Int = #line) {
        LinkageCoreSelfTest.expect(cond, msg, file: file, line: line)
    }

    static func run() {
        testAllFourEdgesDockAnchorAndExpose14ptLip()
        testHoverExpandKeepOpenHaloAndCollapseDelay()
        testTopEdgeMenuBarStripTriggerAndIsolation()
        testArmResetPreventsImmediateReopenAfterEdgeRelease()
        testMultiMonitorSeamExclusionAndCrossing()
        testDragFromCollapsedAndMidSlideLipHasZeroJumpOrDeadZone()
        testInteractiveHitTestingMasksOffWallAndBlocksCollapsedScroll()
        testAlarmCompletionRevealAndAutoCollapse()
        testDisablingEdgeDrawerPreventsDockingAndOvershoot()
        testCornerTieBreakingKeepsActivePreviewStable()
        testLegacySettingsDecodingAndDrawerPersistenceRoundTrip()
        testDrawerSpringRefreshThrottleAndRenderPauseSnapBothOrders()
        testSeamlessReleaseProgressPlungerBoundsAndExpandNow()
        testReanchorAndRestoreRejectInternalSeamAfterClamp()
        testLazyCanInteractAvoidsOcclusionProbeAwayFromEdge()
    }

    private static func testAllFourEdgesDockAnchorAndExpose14ptLip() {
        let edgeStarts: [(DockEdge, EdgePoint)] = [
            (.left,   EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1, y: 360), preset: preset)),
            (.right,  EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1470 - preset.chassisSize - 1, y: 360), preset: preset)),
            (.bottom, EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 600, y: 1), preset: preset)),
            (.top,    EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 600, y: 923 - WidgetSizePreset.plungerHeadroom - preset.chassisSize - 1), preset: preset))
        ]

        for (edge, startOrigin) in edgeStarts {
            var state = EdgeDrawerState()
            _ = state.beginDrag(panelOrigin: startOrigin, preset: preset, currentCollapseProgress: 0)
            let upd = state.updateDrag(panelOrigin: startOrigin, preset: preset, screens: screens, enabled: true)
            expect(upd.previewEdge == edge, "drag touching \(edge.rawValue) previews \(edge.rawValue)")

            let end = state.endDrag(
                panelOrigin: upd.clampedOrigin,
                mouseLocation: EdgePoint(x: 735, y: 450),
                preset: preset,
                screens: screens,
                enabled: true
            )
            guard case .docked(let dockedEdge, let expandedOrigin, let screenIdx) = end else {
                expect(false, "releasing on \(edge.rawValue) must dock")
                continue
            }
            expect(dockedEdge == edge && screenIdx == 0, "docked on \(edge.rawValue) screen 0")
            expect(state.isCollapsed && state.targetCollapseProgress == 1.0, "\(edge.rawValue) enters collapsed drawer state on release")

            let expandedChassis = EdgeDrawerGeometry.chassisRect(panelOrigin: expandedOrigin, preset: preset)
            switch edge {
            case .left:
                expect(abs(expandedChassis.minX - 6.0) < 0.01, "left expanded sits 6pt inside screen minX")
            case .right:
                expect(abs(expandedChassis.maxX - (1470.0 - 6.0)) < 0.01, "right expanded sits 6pt inside screen maxX")
            case .bottom:
                expect(abs(expandedChassis.minY - 6.0) < 0.01, "bottom expanded sits 6pt inside screen minY")
            case .top:
                let plungerTop = expandedChassis.maxY + WidgetSizePreset.plungerHeadroom
                expect(abs(plungerTop - (923.0 - 6.0)) < 0.01, "top expanded plunger sits 6pt below menu bar")
            }

            let collapsedVisible = EdgeDrawerGeometry.visibleChassisScreenRect(
                panelOrigin: expandedOrigin,
                preset: preset,
                edge: edge,
                collapseProgress: 1.0
            )
            switch edge {
            case .left, .right:
                expect(abs(collapsedVisible.width - EdgeDrawerGeometry.exposedLip) < 0.01, "\(edge.rawValue) collapsed lip width is 14pt (got \(collapsedVisible.width))")
                expect(abs(collapsedVisible.height - preset.chassisSize) < 0.01, "\(edge.rawValue) collapsed lip preserves chassis height")
            case .top, .bottom:
                expect(abs(collapsedVisible.height - EdgeDrawerGeometry.exposedLip) < 0.01, "\(edge.rawValue) collapsed lip height is 14pt (got \(collapsedVisible.height))")
                expect(abs(collapsedVisible.width - preset.chassisSize) < 0.01, "\(edge.rawValue) collapsed lip preserves chassis width")
            }
            if edge == .top {
                expect(collapsedVisible.maxY <= primary.visibleFrame.maxY + 0.01, "top collapsed lip never bleeds above menu bar line")
            }
        }
    }

    private static func testHoverExpandKeepOpenHaloAndCollapseDelay() {
        var state = EdgeDrawerState()
        let rightStart = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1470 - preset.chassisSize, y: 360), preset: preset)
        _ = state.beginDrag(panelOrigin: rightStart, preset: preset, currentCollapseProgress: 0)
        guard case .docked(.right, let expandedOrigin, _) = state.endDrag(
            panelOrigin: rightStart,
            mouseLocation: EdgePoint(x: 1300, y: 460),
            preset: preset,
            screens: screens,
            enabled: true
        ) else {
            expect(false, "expected right dock")
            return
        }

        let idleAction = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 700, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 1.0
        )
        expect(idleAction == .none && state.isCollapsed, "cursor away keeps drawer collapsed")

        let blockedByDrag = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 1469, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: true,
            now: 1.1
        )
        expect(blockedByDrag == .none && state.isCollapsed, "dragging another app across edge does not pop drawer open")

        let enterAction = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 1468, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 2.0
        )
        if case .scheduleCheck(let delay) = enterAction {
            expect(abs(delay - EdgeDrawerGeometry.lipHoverOpenDelay) < 0.005, "lip hover schedules 30ms dwell")
        } else {
            expect(false, "expected scheduleCheck on edge hover enter")
        }

        let openAction = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 1468, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 2.04
        )
        expect(openAction == .expand && state.isExpanded, "drawer expands after edge dwell")

        let chassis = EdgeDrawerGeometry.chassisRect(panelOrigin: expandedOrigin, preset: preset)
        let haloAction = state.handlePointerSample(
            mouseLocation: EdgePoint(x: chassis.minX - 18, y: chassis.midY),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 2.5
        )
        expect(haloAction == .none && state.isExpanded, "24pt comfort halo keeps drawer open")

        let heldOutside = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 500, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: true,
            mouseButtonsPressed: false,
            now: 3.0
        )
        expect(heldOutside == .none && state.isExpanded, "keepOpenHeld prevents closing during active interaction or menu")

        let leaveStart = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 500, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 3.1
        )
        if case .scheduleCheck(let delay) = leaveStart {
            expect(abs(delay - EdgeDrawerGeometry.hoverCloseDelay) < 0.005, "leaving halo schedules 350ms collapse delay")
        } else {
            expect(false, "expected scheduleCheck on leave")
        }

        let beforeClose = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 500, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 3.30
        )
        expect(state.isExpanded && beforeClose != .collapse, "stays open before 350ms elapses")

        let collapseAction = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 500, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 3.50
        )
        expect(collapseAction == .collapse && state.isCollapsed, "collapses after 350ms outside halo")
    }

    private static func testTopEdgeMenuBarStripTriggerAndIsolation() {
        var state = EdgeDrawerState()
        let topStart = EdgeDrawerGeometry.panelOrigin(
            forChassisOrigin: EdgePoint(x: 600, y: 923 - WidgetSizePreset.plungerHeadroom - preset.chassisSize),
            preset: preset
        )
        _ = state.beginDrag(panelOrigin: topStart, preset: preset, currentCollapseProgress: 0)
        guard case .docked(.top, let expandedOrigin, _) = state.endDrag(
            panelOrigin: topStart,
            mouseLocation: EdgePoint(x: 700, y: 780),
            preset: preset,
            screens: screens,
            enabled: true
        ) else {
            expect(false, "expected top dock")
            return
        }

        let farMenuBar = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 20, y: 945),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 1.0
        )
        expect(farMenuBar == .none && state.isCollapsed, "unrelated Menu Bar position does not open top drawer")

        let menuEnter = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 704, y: 950),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 2.0
        )
        if case .scheduleCheck(let delay) = menuEnter {
            expect(abs(delay - EdgeDrawerGeometry.outerEdgeHoverOpenDelay) < 0.005, "top Menu Bar strip schedules 70ms dwell")
        } else {
            expect(false, "expected scheduleCheck in Menu Bar strip above top drawer")
        }

        let tooSoon = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 704, y: 950),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 2.04
        )
        expect(state.isCollapsed && tooSoon != .expand, "top Menu Bar swipe under 70ms does not false-trigger")

        let menuOpen = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 704, y: 950),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 2.08
        )
        expect(menuOpen == .expand && state.isExpanded, "top drawer opens after 70ms dwell in Menu Bar band")
    }

    private static func testArmResetPreventsImmediateReopenAfterEdgeRelease() {
        var state = EdgeDrawerState()
        let leftStart = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: -10, y: 400), preset: preset)
        _ = state.beginDrag(panelOrigin: leftStart, preset: preset, currentCollapseProgress: 0)
        guard case .docked(.left, let expandedOrigin, _) = state.endDrag(
            panelOrigin: leftStart,
            mouseLocation: EdgePoint(x: 2, y: 450),
            preset: preset,
            screens: screens,
            enabled: true
        ) else {
            expect(false, "expected left dock")
            return
        }

        let jammed = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 2, y: 450),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 5.0
        )
        expect(jammed == .none && state.isCollapsed, "cursor still at edge after release does not immediately reopen")

        _ = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 120, y: 450),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 5.1
        )
        _ = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 2, y: 450),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 5.2
        )
        let reopened = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 2, y: 450),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 5.25
        )
        expect(reopened == .expand && state.isExpanded, "returning to edge after pulling away reopens drawer")
    }

    private static func testMultiMonitorSeamExclusionAndCrossing() {
        let leftScreen = ScreenBounds(
            frame: EdgeRect(minX: 0, minY: 0, width: 1440, height: 900),
            visibleFrame: EdgeRect(minX: 0, minY: 0, width: 1440, height: 875)
        )
        let rightScreen = ScreenBounds(
            frame: EdgeRect(minX: 1440, minY: 0, width: 1920, height: 1200),
            visibleFrame: EdgeRect(minX: 1440, minY: 0, width: 1920, height: 1175)
        )
        let dual = [leftScreen, rightScreen]

        var state = EdgeDrawerState()
        let seamOrigin = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1440 - preset.chassisSize, y: 300), preset: preset)
        _ = state.beginDrag(panelOrigin: seamOrigin, preset: preset, currentCollapseProgress: 0)
        let seamUpdate = state.updateDrag(panelOrigin: seamOrigin, preset: preset, screens: dual, enabled: true)
        expect(seamUpdate.previewEdge == nil, "shared seam between dual monitors does not trigger docking")

        let crossingOrigin = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1400, y: 300), preset: preset)
        let clampedCross = EdgeDrawerGeometry.clampDragOrigin(crossingOrigin, preset: preset, screens: dual)
        expect(abs(clampedCross.x - crossingOrigin.x) < 0.01, "dragging across shared monitor seam is unclamped")

        let outerRight = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 3360 - preset.chassisSize, y: 300), preset: preset)
        let outerUpdate = state.updateDrag(panelOrigin: outerRight, preset: preset, screens: dual, enabled: true)
        expect(outerUpdate.previewEdge == .right, "outer right edge of second monitor previews right dock")

        let partialOverlapChassis = EdgeDrawerGeometry.chassisRect(
            panelOrigin: EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1441, y: 840), preset: preset),
            preset: preset
        )
        expect(!EdgeDrawerGeometry.isEdgeOpen(.left, on: 1, chassis: partialOverlapChassis, screens: dual), "partially overlapping monitor seam stays non-dockable")

        let clearOverhangChassis = EdgeDrawerGeometry.chassisRect(
            panelOrigin: EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1441, y: 920), preset: preset),
            preset: preset
        )
        expect(EdgeDrawerGeometry.isEdgeOpen(.left, on: 1, chassis: clearOverhangChassis, screens: dual), "non-overlapping upper overhang above neighbor monitor is dockable")
    }

    private static func testDragFromCollapsedAndMidSlideLipHasZeroJumpOrDeadZone() {
        for testPreset in [WidgetSizePreset.medium, WidgetSizePreset.large] {
            let starts: [(DockEdge, EdgePoint, EdgePoint)] = [
                (.left,   EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 0, y: 360), preset: testPreset), EdgePoint(x: 240, y: 0)),
                (.right,  EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1470 - testPreset.chassisSize, y: 360), preset: testPreset), EdgePoint(x: -240, y: 0)),
                (.bottom, EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 600, y: 0), preset: testPreset), EdgePoint(x: 0, y: 240)),
                (.top,    EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 600, y: 923 - WidgetSizePreset.plungerHeadroom - testPreset.chassisSize), preset: testPreset), EdgePoint(x: 0, y: -260))
            ]

            for (edge, edgeOrigin, pullDelta) in starts {
                var state = EdgeDrawerState()
                _ = state.beginDrag(panelOrigin: edgeOrigin, preset: testPreset, currentCollapseProgress: 0)
                guard case .docked(let dockedEdge, let expandedOrigin, _) = state.endDrag(
                    panelOrigin: edgeOrigin,
                    mouseLocation: EdgePoint(x: 700, y: 400),
                    preset: testPreset,
                    screens: screens,
                    enabled: true
                ) else {
                    expect(false, "expected \(edge.rawValue) dock")
                    continue
                }
                expect(dockedEdge == edge, "docked on \(edge.rawValue)")

                let adjusted = state.beginDrag(panelOrigin: expandedOrigin, preset: testPreset, currentCollapseProgress: 1.0)
                let frame1 = state.updateDrag(panelOrigin: adjusted, preset: testPreset, screens: screens, enabled: true)
                let jump = hypot(frame1.clampedOrigin.x - adjusted.x, frame1.clampedOrigin.y - adjusted.y)
                expect(jump < 0.01, "\(testPreset.rawValue) \(edge.rawValue) collapsed lip drag has zero frame-1 jump (got \(jump))")

                let halfPull = EdgePoint(x: adjusted.x + pullDelta.x * 0.5, y: adjusted.y + pullDelta.y * 0.5)
                let midMove = state.updateDrag(panelOrigin: halfPull, preset: testPreset, screens: screens, enabled: true)
                let midMoved = hypot(midMove.clampedOrigin.x - adjusted.x, midMove.clampedOrigin.y - adjusted.y)
                let expectedMid = hypot(pullDelta.x * 0.5, pullDelta.y * 0.5)
                expect(abs(midMoved - expectedMid) < 0.01, "\(testPreset.rawValue) \(edge.rawValue) inward pull moves 1:1 with zero dead zone")

                let fullPull = EdgePoint(x: adjusted.x + pullDelta.x, y: adjusted.y + pullDelta.y)
                let fullMove = state.updateDrag(panelOrigin: fullPull, preset: testPreset, screens: screens, enabled: true)
                let end = state.endDrag(
                    panelOrigin: fullMove.clampedOrigin,
                    mouseLocation: EdgePoint(x: 700, y: 450),
                    preset: testPreset,
                    screens: screens,
                    enabled: true
                )
                if case .floating = end {
                    expect(state.dockedEdge == nil, "\(testPreset.rawValue) \(edge.rawValue) pulling inward and releasing undocks cleanly")
                } else {
                    expect(false, "\(testPreset.rawValue) \(edge.rawValue) releasing inward must undock instead of re-docking")
                }
            }
        }

        var midState = EdgeDrawerState()
        let rightStart = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1470 - preset.chassisSize, y: 360), preset: preset)
        _ = midState.beginDrag(panelOrigin: rightStart, preset: preset, currentCollapseProgress: 0)
        guard case .docked(.right, let expandedRight, _) = midState.endDrag(
            panelOrigin: rightStart,
            mouseLocation: EdgePoint(x: 700, y: 400),
            preset: preset,
            screens: screens,
            enabled: true
        ) else {
            expect(false, "expected right dock for mid-slide check")
            return
        }
        let midAdjusted = midState.beginDrag(panelOrigin: expandedRight, preset: preset, currentCollapseProgress: 0.5)
        let midFrame1 = midState.updateDrag(panelOrigin: midAdjusted, preset: preset, screens: screens, enabled: true)
        expect(abs(midFrame1.clampedOrigin.x - midAdjusted.x) < 0.01, "mid-slide grab has zero frame-1 teleport")
    }

    private static func testInteractiveHitTestingMasksOffWallAndBlocksCollapsedScroll() {
        let panelCenterX = preset.panelWidth / 2.0
        let panelCenterY = WidgetSizePreset.bottomPadding + preset.chassisSize / 2.0

        expect(
            EdgeDrawerGeometry.containsInteractivePoint(x: panelCenterX, y: panelCenterY, preset: preset, edge: nil, collapseProgress: 0, chassisOnly: true),
            "floating center hits chassis"
        )
        expect(
            !EdgeDrawerGeometry.containsInteractivePoint(x: panelCenterX, y: panelCenterY, preset: preset, edge: .right, collapseProgress: 1.0, chassisOnly: false),
            "collapsed right drawer passes through old center interior"
        )
        let wallX = WidgetSizePreset.horizontalPadding + preset.chassisSize + EdgeDrawerGeometry.openGap
        expect(
            EdgeDrawerGeometry.containsInteractivePoint(x: wallX - 5.0, y: panelCenterY, preset: preset, edge: .right, collapseProgress: 1.0, chassisOnly: false),
            "collapsed right drawer lip is inside interactive bounds"
        )
        expect(
            !EdgeDrawerGeometry.containsInteractivePoint(x: wallX + 5.0, y: panelCenterY, preset: preset, edge: .right, collapseProgress: 1.0, chassisOnly: false),
            "points past dock wall never hit interactive bounds"
        )
        expect(
            !EdgeDrawerGeometry.containsInteractivePoint(x: wallX - 5.0, y: panelCenterY, preset: preset, edge: .right, collapseProgress: 1.0, chassisOnly: true),
            "collapsed drawer blocks accidental scrollWheel adjustments"
        )
    }

    private static func testAlarmCompletionRevealAndAutoCollapse() {
        var state = EdgeDrawerState()
        let bottomStart = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 600, y: 0), preset: preset)
        _ = state.beginDrag(panelOrigin: bottomStart, preset: preset, currentCollapseProgress: 0)
        guard case .docked(.bottom, let expandedOrigin, _) = state.endDrag(
            panelOrigin: bottomStart,
            mouseLocation: EdgePoint(x: 700, y: 500),
            preset: preset,
            screens: screens,
            enabled: true
        ) else {
            expect(false, "expected bottom dock")
            return
        }

        expect(state.revealBriefly(duration: 4.0, now: 10.0) && state.isExpanded, "alarm completion reveals collapsed drawer")

        let duringReveal = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 700, y: 500),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 12.0
        )
        expect(state.isExpanded && duringReveal != .collapse, "stays revealed during pin window")

        _ = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 700, y: 500),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 14.1
        )
        let afterGrace = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 700, y: 500),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: { true },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 14.5
        )
        expect(afterGrace == .collapse && state.isCollapsed, "auto-collapses after alarm reveal timeout when untouched")
    }

    private static func testDisablingEdgeDrawerPreventsDockingAndOvershoot() {
        var state = EdgeDrawerState()
        let pushedTop = EdgeDrawerGeometry.panelOrigin(
            forChassisOrigin: EdgePoint(x: 600, y: 923 - preset.chassisSize + 10),
            preset: preset
        )
        _ = state.beginDrag(panelOrigin: pushedTop, preset: preset, currentCollapseProgress: 0)
        let upd = state.updateDrag(panelOrigin: pushedTop, preset: preset, screens: screens, enabled: false)
        expect(upd.previewEdge == nil, "disabled edge drawer never previews docking")
        let clampedChassis = EdgeDrawerGeometry.chassisRect(panelOrigin: upd.clampedOrigin, preset: preset)
        expect(clampedChassis.maxY + WidgetSizePreset.plungerHeadroom <= primary.visibleFrame.maxY + 0.01, "disabled edge drawer keeps top plunger strictly below Menu Bar")

        let end = state.endDrag(
            panelOrigin: upd.clampedOrigin,
            mouseLocation: EdgePoint(x: 700, y: 400),
            preset: preset,
            screens: screens,
            enabled: false
        )
        if case .floating = end {
            expect(state.dockedEdge == nil, "disabled edge drawer stays floating on edge release")
        } else {
            expect(false, "expected floating when disabled")
        }
    }

    private static func testCornerTieBreakingKeepsActivePreviewStable() {
        let cornerOrigin = EdgeDrawerGeometry.panelOrigin(
            forChassisOrigin: EdgePoint(x: 1470 - preset.chassisSize, y: 0),
            preset: preset
        )
        let first = EdgeDrawerGeometry.detectEdgeCandidate(panelOrigin: cornerOrigin, preset: preset, screens: screens, currentPreview: nil)
        expect(first?.edge == .right, "deterministic corner tie-break prefers right over bottom at equal penetration")
        let keptBottom = EdgeDrawerGeometry.detectEdgeCandidate(panelOrigin: cornerOrigin, preset: preset, screens: screens, currentPreview: .bottom)
        expect(keptBottom?.edge == .bottom, "corner tie-break preserves current preview edge to prevent flicker")
    }

    private static func testLegacySettingsDecodingAndDrawerPersistenceRoundTrip() {
        let legacyJSON = """
        {
          "mode": "paused",
          "isStopwatch": false,
          "totalSeconds": 1500,
          "remainingSeconds": 720,
          "elapsedSeconds": 0,
          "zenithFaceIdx": 2,
          "savedAtEpoch": 1700000000,
          "bezelPresets": [25, 50, 5, 15],
          "theme": "walnut-wood",
          "motionVariant": "steady-text",
          "scrollSound": "wood-deep",
          "scrollScaleEnabled": false,
          "presetSound": "desk-thud",
          "alarmSound": "marimba-3",
          "soundMuted": true,
          "wheelInverted": true,
          "idleDisplay": "timer",
          "sizePreset": "lg",
          "windowLayer": "floating",
          "hapticsEnabled": false,
          "windowX": 420.5,
          "windowY": 310.25
        }
        """.data(using: .utf8)!

        let decoded = try? JSONDecoder().decode(PersistedSettings.self, from: legacyJSON)
        expect(decoded != nil, "legacy v1.0.2 JSON decodes without losing user settings")
        if let s = decoded {
            expect(s.theme == .walnutWood && s.sizePreset == .large && s.windowLayer == .floating, "legacy preferences preserved")
            expect(s.edgeDrawerEnabled == true && s.dockedEdge == nil, "new drawer fields default safely for legacy JSON")
            expect(s.windowX == 420.5 && s.windowY == 310.25, "legacy window origin preserved")
        }

        let engine = TimerEngine()
        engine.edgeDrawerEnabled = true
        engine.dockedEdge = .top
        let exported = engine.exportSettings(windowOrigin: (100, 200))
        let data = try? JSONEncoder().encode(exported)
        let roundTripped = data.flatMap { try? JSONDecoder().decode(PersistedSettings.self, from: $0) }
        expect(roundTripped?.edgeDrawerEnabled == true && roundTripped?.dockedEdge == .top, "drawer settings round-trip cleanly")

        engine.edgeDrawerEnabled = false
        let disabledExport = engine.exportSettings(windowOrigin: (100, 200))
        expect(disabledExport.dockedEdge == nil, "export clears dockedEdge when edgeDrawerEnabled is false")
    }

    private static func testDrawerSpringRefreshThrottleAndRenderPauseSnapBothOrders() {
        let engine = TimerEngine()
        var wakeCount = 0
        engine.onWakeHighRefresh = { wakeCount += 1 }
        engine.setDrawerTargetCollapse(1.0)
        expect(wakeCount == 1 && engine.needsHighRefresh, "collapse target wakes 120Hz loop")

        var t = 1.0
        for _ in 0..<80 {
            engine.stepFrame(dt: 1.0 / 120.0, now: t)
            expect(engine.drawerCollapseProgress >= 0.0 && engine.drawerCollapseProgress <= 1.0, "drawer spring stays clamped in [0, 1]")
            t += 1.0 / 120.0
        }
        expect(engine.drawerCollapseProgress == 1.0 && !engine.needsHighRefresh, "drawer collapse settles cleanly at 1.0 and drops back to 1Hz")

        engine.setDrawerTargetCollapse(0.0)
        expect(engine.needsHighRefresh, "expand target wakes 120Hz loop")
        for _ in 0..<80 {
            engine.stepFrame(dt: 1.0 / 120.0, now: t)
            expect(engine.drawerCollapseProgress >= 0.0 && engine.drawerCollapseProgress <= 1.0, "expand spring stays clamped in [0, 1]")
            t += 1.0 / 120.0
        }
        expect(engine.drawerCollapseProgress == 0.0 && !engine.needsHighRefresh, "drawer expand settles cleanly at 0.0 and drops back to 1Hz")

        engine.setDrawerTargetCollapse(1.0)
        engine.stepFrame(dt: 1.0 / 120.0, now: t)
        engine.setRenderPaused(true, now: t + 0.01)
        expect(engine.drawerCollapseProgress == 1.0 && !engine.needsHighRefresh, "render pause after collapse target snaps spring to 1.0")

        let pausedEngine = TimerEngine()
        pausedEngine.setRenderPaused(true, now: 1.0)
        pausedEngine.setDrawerTargetCollapse(1.0)
        expect(pausedEngine.drawerCollapseProgress == 1.0 && !pausedEngine.needsHighRefresh, "collapse target while already render-paused snaps immediately to 1.0")
    }

    private static func testSeamlessReleaseProgressPlungerBoundsAndExpandNow() {
        let expandedRight = EdgeDrawerGeometry.anchoredExpandedOrigin(
            for: .right,
            currentPanelOrigin: EdgePoint(x: 1300, y: 300),
            preset: preset,
            screen: primary
        )
        let overshotRight = EdgePoint(x: expandedRight.x + 18.0, y: expandedRight.y)
        let initP = EdgeDrawerGeometry.initialCollapseProgress(
            from: overshotRight,
            expandedOrigin: expandedRight,
            edge: .right,
            preset: preset
        )
        let reconstructed = EdgeDrawerGeometry.visualOffsetAppKit(edge: .right, preset: preset, collapseProgress: initP)
        expect(abs((expandedRight.x + reconstructed.x) - overshotRight.x) < 0.01, "initialCollapseProgress preserves exact release X with zero twitch")

        let midX = preset.panelWidth / 2.0
        let plungerY = WidgetSizePreset.bottomPadding + preset.chassisSize + 8.0
        expect(preset.containsInteractivePoint(x: midX + 12.0, y: plungerY, panelWidth: preset.panelWidth, panelHeight: preset.panelHeight), "visible plunger collar edge remains clickable")
        expect(!preset.containsInteractivePoint(x: midX + 15.0, y: plungerY, panelWidth: preset.panelWidth, panelHeight: preset.panelHeight), "empty space outside visible plunger collar is excluded")

        var state = EdgeDrawerState()
        let rightStart = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1470 - preset.chassisSize, y: 360), preset: preset)
        _ = state.beginDrag(panelOrigin: rightStart, preset: preset, currentCollapseProgress: 0)
        _ = state.endDrag(panelOrigin: rightStart, mouseLocation: EdgePoint(x: 700, y: 400), preset: preset, screens: screens, enabled: true)
        expect(state.isCollapsed && state.expandNow() && state.isExpanded, "expandNow transitions collapsed drawer straight to expanded")
    }

    private static func testReanchorAndRestoreRejectInternalSeamAfterClamp() {
        let leftScreen = ScreenBounds(
            frame: EdgeRect(minX: 0, minY: 0, width: 1440, height: 900),
            visibleFrame: EdgeRect(minX: 0, minY: 0, width: 1440, height: 875)
        )
        let tallRight = ScreenBounds(
            frame: EdgeRect(minX: 1440, minY: 0, width: 1920, height: 1200),
            visibleFrame: EdgeRect(minX: 1440, minY: 0, width: 1920, height: 1155)
        )
        let shrunkRight = ScreenBounds(
            frame: EdgeRect(minX: 1440, minY: 0, width: 1920, height: 1080),
            visibleFrame: EdgeRect(minX: 1440, minY: 0, width: 1920, height: 1055)
        )

        var state = EdgeDrawerState()
        let overhangOrigin = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1441, y: 920), preset: .medium)
        let restored = state.restoreDocked(edge: .left, panelOrigin: overhangOrigin, preset: .medium, screens: [leftScreen, tallRight])
        expect(restored.restored && state.dockedEdge == .left, "open upper overhang restores left dock")

        let resized = state.reanchor(currentPanelOrigin: restored.expandedOrigin, preset: .large, screens: [leftScreen, tallRight])
        expect(!resized.keptDocked && state.dockedEdge == nil, "resizing md->lg into internal monitor seam undocks instead of docking on seam")

        var shrunkState = EdgeDrawerState()
        let restoredAgain = shrunkState.restoreDocked(edge: .left, panelOrigin: overhangOrigin, preset: .medium, screens: [leftScreen, tallRight])
        expect(restoredAgain.restored, "re-docked on open overhang before monitor shrink")
        let afterShrink = shrunkState.reanchor(currentPanelOrigin: restoredAgain.expandedOrigin, preset: .medium, screens: [leftScreen, shrunkRight])
        expect(!afterShrink.keptDocked && shrunkState.dockedEdge == nil, "shrinking monitor height into shared seam undocks cleanly")
    }

    private static func testLazyCanInteractAvoidsOcclusionProbeAwayFromEdge() {
        var state = EdgeDrawerState()
        let rightStart = EdgeDrawerGeometry.panelOrigin(forChassisOrigin: EdgePoint(x: 1470 - preset.chassisSize, y: 360), preset: preset)
        _ = state.beginDrag(panelOrigin: rightStart, preset: preset, currentCollapseProgress: 0)
        guard case .docked(.right, let expandedOrigin, _) = state.endDrag(
            panelOrigin: rightStart,
            mouseLocation: EdgePoint(x: 700, y: 400),
            preset: preset,
            screens: screens,
            enabled: true
        ) else {
            expect(false, "expected right dock")
            return
        }

        var probeCalls = 0
        _ = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 500, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: {
                probeCalls += 1
                return true
            },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 1.0
        )
        expect(probeCalls == 0, "canInteract closure is not evaluated when cursor is away from trigger zone")

        _ = state.handlePointerSample(
            mouseLocation: EdgePoint(x: 1468, y: 460),
            expandedPanelOrigin: expandedOrigin,
            preset: preset,
            screen: primary,
            canInteract: {
                probeCalls += 1
                return true
            },
            keepOpenHeld: false,
            mouseButtonsPressed: false,
            now: 1.1
        )
        expect(probeCalls == 1, "canInteract closure is evaluated once cursor hits trigger zone")
    }
}
