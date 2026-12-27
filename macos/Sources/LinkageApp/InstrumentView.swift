import AppKit
import SwiftUI
import LinkageCore

struct InstrumentView: View {
    @ObservedObject var engine: TimerEngine
    var onBeginWindowDrag: () -> Void
    var onMoveWindowDrag: () -> Void
    var onEndWindowDrag: () -> Void
    var onFocusRequest: () -> Void
    var onRevealDrawer: () -> Void

    @State private var isDraggingWindow = false
    @State private var lastScreenMouseX: CGFloat = 0

    private var palette: ThemePalette {
        ThemePalette.forTheme(engine.theme)
    }

    var body: some View {
        let size = engine.sizePreset.chassisSize
        let dialSize = engine.sizePreset.dialSize
        let radius = engine.sizePreset.cornerRadius
        let lift = max(0.0, min(1.0, engine.dragLift))
        let collapse = max(0.0, min(1.0, engine.drawerCollapseProgress))
        let shadowFade = engine.dockedEdge == nil ? 1.0 : (1.0 - 0.55 * collapse)
        let shadowRadiusFade = engine.dockedEdge == nil ? 1.0 : (1.0 - 0.65 * collapse)
        let shadowOpacity = (0.34 + 0.08 * lift) * shadowFade
        let shadowRadius = (14.0 + 8.0 * lift) * shadowRadiusFade
        let shadowOffsetY = (7.0 + 5.0 * lift) * shadowFade
        let tiltRad = (engine.dragSwayZ + engine.strainZ) * .pi / 180.0
        let shadowX = sin(tiltRad) * shadowOffsetY
        let shadowY = cos(tiltRad) * shadowOffsetY
        let drawerOffset: EdgePoint = {
            guard let edge = engine.dockedEdge else { return EdgePoint(x: 0, y: 0) }
            return EdgeDrawerGeometry.visualOffsetSwiftUI(
                edge: edge,
                preset: engine.sizePreset,
                collapseProgress: collapse
            )
        }()

        ZStack(alignment: .top) {
            // Back Layer: Top 12-o'clock Moving Plunger Rod (retracts cleanly INSIDE the housing — zero front-face clipping!)
            topPlungerRod()

            // Middle Layer: Main CNC Squircle Instrument
            ZStack {
                // Chassis shell + world-space drop shadow (applied AFTER shellRollZ so light stays downward)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: palette.chassisStops,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Group {
                            if palette.isWood {
                                WoodGrainOverlay()
                                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                            }
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                engine.isFocused ? palette.signal.opacity(0.85) : palette.chassisBorder,
                                lineWidth: engine.isFocused ? 1.5 : 1.0
                            )
                    )
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(engine.shellRollZ))
                    .shadow(
                        color: Color.black.opacity(shadowOpacity),
                        radius: shadowRadius,
                        x: shadowX,
                        y: shadowY
                    )

                // Rotating front hardware (pins, bezel numbers, OLED dial)
                ZStack {
                    // 4 Micro Corner Precision Pins
                    cornerPins(size: size)

                    // 4 Laser-Etched Symmetric Bezel Gear Numbers
                    ForEach(0..<4, id: \.self) { idx in
                        bezelEdgeButton(faceIdx: idx, chassisSize: size, dialSize: dialSize)
                    }

                    // Recessed Circular Matte OLED Dial (Central Push-Clutch)
                    dialFace(dialSize: dialSize)
                        .scaleEffect(engine.isClutchPressed ? 0.965 : 1.0)
                        .animation(.easeOut(duration: 0.06), value: engine.isClutchPressed)
                }
                .frame(width: size, height: size)
                .rotationEffect(.degrees(engine.shellRollZ))

                if let previewEdge = engine.drawerPreviewEdge {
                    edgeDockPreviewRail(edge: previewEdge, size: size)
                }

                if let dockedEdge = engine.dockedEdge, collapse > 0.55 {
                    collapsedDrawerGrip(edge: dockedEdge, size: size, collapse: collapse)
                }

                if engine.drawerCollapseProgress >= EdgeDrawerGeometry.collapsedScrollBlockProgress {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.clear)
                        .frame(width: size, height: size)
                        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                        .onTapGesture {
                            onRevealDrawer()
                        }
                }
            }
            .padding(.top, WidgetSizePreset.plungerHeadroom)

            // Front Layer: Flush Rim Collar & Top Plunger Tap Hitbox (sits strictly on top edge, clear of bezel digits!)
            topPlungerCollarAndHitbox()
        }
        .scaleEffect(1.0 + engine.dragLift * 0.025 - engine.pressDepth * 0.035)
        .offset(y: engine.bounceY + engine.pressDepth * 3.5)
        .rotationEffect(.degrees(engine.dragSwayZ + engine.strainZ))
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { _ in
                    let mouseX = NSEvent.mouseLocation.x
                    if !isDraggingWindow {
                        isDraggingWindow = true
                        lastScreenMouseX = mouseX
                        engine.cancelClutchPressWithoutToggle()
                        engine.targetDragLift = 1.0
                        onBeginWindowDrag()
                    }
                    let vx = mouseX - lastScreenMouseX
                    lastScreenMouseX = mouseX
                    engine.targetDragSwayZ = max(-6, min(6, Double(vx) * 0.28))
                    engine.wakeHighRefresh()
                    onMoveWindowDrag()
                }
                .onEnded { _ in
                    isDraggingWindow = false
                    engine.targetDragLift = 0
                    engine.targetDragSwayZ = 0
                    engine.wakeHighRefresh()
                    onEndWindowDrag()
                }
        )
        .padding(.horizontal, WidgetSizePreset.horizontalPadding)
        .padding(.top, WidgetSizePreset.topPadding)
        .padding(.bottom, WidgetSizePreset.bottomPadding)
        .offset(x: drawerOffset.x, y: drawerOffset.y)
        .frame(width: engine.sizePreset.panelWidth, height: engine.sizePreset.panelHeight, alignment: .center)
        .clipShape(EdgeDrawerClipShape(edge: engine.dockedEdge, preset: engine.sizePreset))
        .background(Color.clear)
    }

    private func edgeDockPreviewRail(edge: DockEdge, size: Double) -> some View {
        let barLength = max(44.0, size * 0.36)
        let inset = size / 2.0 - 4.0
        let isHorizontal = (edge == .top || edge == .bottom)
        let pos: CGPoint = {
            switch edge {
            case .top:    return CGPoint(x: 0, y: -inset)
            case .bottom: return CGPoint(x: 0, y: inset)
            case .left:   return CGPoint(x: -inset, y: 0)
            case .right:  return CGPoint(x: inset, y: 0)
            }
        }()

        return Capsule(style: .continuous)
            .fill(palette.signal)
            .frame(width: isHorizontal ? barLength : 3.0, height: isHorizontal ? 3.0 : barLength)
            .shadow(color: palette.signalGlow, radius: 6, x: 0, y: 0)
            .offset(x: pos.x, y: pos.y)
            .allowsHitTesting(false)
    }

    private func collapsedDrawerGrip(edge: DockEdge, size: Double, collapse: Double) -> some View {
        let opacity = min(1.0, max(0.0, (collapse - 0.55) / 0.35))
        let isHorizontal = (edge == .top || edge == .bottom)
        let gripLength = max(28.0, size * 0.18)
        let inset = size / 2.0 - 5.5
        let pos: CGPoint = {
            switch edge {
            case .left:   return CGPoint(x: inset, y: 0)
            case .right:  return CGPoint(x: -inset, y: 0)
            case .top:    return CGPoint(x: 0, y: inset)
            case .bottom: return CGPoint(x: 0, y: -inset)
            }
        }()
        let gripColor: Color = {
            switch engine.mode {
            case .running, .done: return palette.signal
            case .paused:         return palette.signal.opacity(0.55)
            case .idle, .adjusting: return palette.chassisBorder
            }
        }()
        let isLit = (engine.mode == .running || engine.mode == .done)

        return Capsule(style: .continuous)
            .fill(gripColor)
            .frame(width: isHorizontal ? gripLength : 3.0, height: isHorizontal ? 3.0 : gripLength)
            .shadow(color: isLit ? palette.signalGlow.opacity(0.75) : .clear, radius: 3, x: 0, y: 0)
            .opacity(opacity)
            .offset(x: pos.x, y: pos.y)
            .allowsHitTesting(false)
    }

    // MARK: - Top 12-o'clock Mechanical Locking Plunger (Retracts Inside Housing — Zero Clipping!)
    private func topPlungerRod() -> some View {
        let rodOffset: CGFloat = {
            if engine.mode == .paused { return 7.0 }   // Cap sits flush on rim collar; stem fully retracted inside!
            if engine.isClutchPressed { return 4.0 }
            return 1.0
        }()
        let capActive = engine.isZenithAligned || engine.mode == .paused
        let capWidth: CGFloat = engine.mode == .paused ? 22 : (engine.isCustomRatchet ? 14 : 20)

        return VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: capActive ? palette.plungerCapActive : palette.plungerCapIdle,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(capActive ? Color.clear : palette.chassisBorder, lineWidth: 0.75)
                )
                .frame(width: capWidth, height: 5)
                .shadow(color: capActive ? palette.signalGlow : .clear, radius: 5, x: 0, y: 0)

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: palette.plungerStemStops,
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 9, height: 10)
        }
        .offset(y: rodOffset)
        .animation(.spring(response: 0.18, dampingFraction: 0.72), value: rodOffset)
        .allowsHitTesting(false)
    }

    private func topPlungerCollarAndHitbox() -> some View {
        ZStack(alignment: .top) {
            // Milled Collar flush on the y=14 top chassis rim (extends only 1.5px inside — always clear of digits)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(palette.plungerCollar)
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(engine.mode == .paused ? palette.signal : palette.chassisBorder, lineWidth: 1)
                )
                .frame(width: 24, height: 4)
                .shadow(color: engine.mode == .paused ? palette.signalGlow.opacity(0.65) : .clear, radius: 4)
                .offset(y: 12)
        }
        .frame(width: 26, height: 18, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture {
            if engine.drawerCollapseProgress >= EdgeDrawerGeometry.collapsedScrollBlockProgress {
                onRevealDrawer()
                return
            }
            onFocusRequest()
            engine.pressClutchDown()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                engine.handleDialTap(now: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    // MARK: - 4 Corner Micro Pins
    private func cornerPins(size: Double) -> some View {
        let inset = size / 2 - 15
        return ZStack {
            Circle().fill(palette.chassisBorder).frame(width: 3, height: 3).offset(x: -inset, y: -inset)
            Circle().fill(palette.chassisBorder).frame(width: 3, height: 3).offset(x:  inset, y: -inset)
            Circle().fill(palette.chassisBorder).frame(width: 3, height: 3).offset(x: -inset, y:  inset)
            Circle().fill(palette.chassisBorder).frame(width: 3, height: 3).offset(x:  inset, y:  inset)
        }
        .allowsHitTesting(false)
    }

    // MARK: - 4 Symmetric Engraved Bezel Gear Faces
    private func bezelEdgeButton(faceIdx: Int, chassisSize: Double, dialSize: Double) -> some View {
        let isZenith = (faceIdx == engine.zenithFaceIdx) && !engine.isCustomRatchet
        let isFlashed = (engine.lockFlashedFaceIdx == faceIdx)
        let half = chassisSize / 2
        let bezelInset = max(15.5, (chassisSize - dialSize) / 4.0 + 1.5)
        let offsetAmt = half - bezelInset

        let pos: CGPoint = {
            switch faceIdx {
            case 0: return CGPoint(x: 0, y: -offsetAmt)
            case 1: return CGPoint(x: offsetAmt, y: 0)
            case 2: return CGPoint(x: 0, y: offsetAmt)
            default: return CGPoint(x: -offsetAmt, y: 0)
            }
        }()

        let hitW: CGFloat = (faceIdx == 0 || faceIdx == 2) ? 58 : 30
        let hitH: CGFloat = (faceIdx == 0 || faceIdx == 2) ? 30 : 58
        let minVal = faceIdx < engine.bezelPresets.count ? engine.bezelPresets[faceIdx] : 30
        let faceLabel = (minVal == 0) ? "∞" : String(format: "%02d", minVal)

        return Text(faceLabel)
            .font(.system(size: minVal == 0 ? chassisSize * 0.088 : chassisSize * 0.064, weight: isZenith ? .bold : .semibold, design: .monospaced))
            .foregroundColor(isFlashed ? palette.signal : (isZenith ? palette.bezelTextZenith : palette.bezelText))
            .opacity(engine.mode == .paused && isZenith ? 0.65 : 1.0)
            .shadow(color: isZenith ? palette.signalGlow.opacity(0.6) : .clear, radius: 5)
            // Keep all 4 bezel numbers effortlessly upright at all angles!
            .rotationEffect(.degrees(-engine.shellRollZ))
            .frame(width: hitW, height: hitH)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isFlashed ? palette.signalSoft : Color.clear)
            )
            .contentShape(Rectangle())
            .offset(x: pos.x, y: pos.y)
            .onTapGesture {
                if engine.drawerCollapseProgress >= EdgeDrawerGeometry.collapsedScrollBlockProgress {
                    onRevealDrawer()
                    return
                }
                onFocusRequest()
                engine.handleBezelClick(faceIdx: faceIdx, now: ProcessInfo.processInfo.systemUptime)
            }
    }

    // MARK: - Recessed Circular Matte OLED Dial
    private func dialFace(dialSize: Double) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [palette.dialInner, palette.dialOuter],
                        center: UnitPoint(x: 0.5, y: 0.42),
                        startRadius: 2,
                        endRadius: dialSize * 0.55
                    )
                )
                .overlay(
                    Circle()
                        .strokeBorder(engine.isClutchPressed ? palette.signal : palette.dialRingBorder, lineWidth: 1.5)
                )

            // Counter-rotated gyro-stabilized screen (0° rock-steady center text!)
            ZStack {
                // 60-Tooth Precision Mechanical Scale
                Canvas { ctx, sz in
                    let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
                    let scale = sz.width / 200.0
                    let litInfo = computeLitTeeth()

                    for i in 0..<60 {
                        let deg = -90.0 + Double(i) * 6.0 + engine.ratchetVisualAngle
                        let rad = deg * .pi / 180.0
                        let isQuarter = (i % 15 == 0)
                        let isMajor = (i % 5 == 0)
                        let rOut = 91.0 * scale
                        let rIn = (isQuarter ? 77.5 : (isMajor ? 80.0 : 84.0)) * scale

                        var p = Path()
                        p.move(to: CGPoint(x: center.x + CGFloat(cos(rad) * rIn), y: center.y + CGFloat(sin(rad) * rIn)))
                        p.addLine(to: CGPoint(x: center.x + CGFloat(cos(rad) * rOut), y: center.y + CGFloat(sin(rad) * rOut)))

                        let color: Color
                        if litInfo.isClock {
                            if i == engine.wallSecond {
                                color = palette.signal
                            } else if i == (engine.wallSecond + 59) % 60 {
                                color = palette.tickOn.opacity(0.35)
                            } else {
                                color = isMajor ? palette.tickMajorOff : palette.tickOff
                            }
                        } else if i < litInfo.litCount {
                            color = (i == litInfo.litCount - 1) ? palette.signal : palette.tickOn.opacity(0.88)
                        } else {
                            color = isMajor ? palette.tickMajorOff : palette.tickOff
                        }

                        let lw = (isQuarter ? 2.2 : (isMajor ? 1.7 : 1.15)) * scale
                        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: lw, lineCap: .butt))
                    }
                }

                // 0.5s-Debounced Auto-Engage Sweep Arc
                if engine.isLockArcSweeping && engine.lockArcProgress > 0.005 {
                    Circle()
                        .trim(from: 0, to: CGFloat(engine.lockArcProgress))
                        .stroke(palette.signal, style: StrokeStyle(lineWidth: 1.8, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                        .frame(width: dialSize * 0.69, height: dialSize * 0.69)
                }

                // Center Telemetry & Dead-Center Time
                VStack(spacing: 0) {
                    // Top Micro Status + 1px LED
                    HStack(spacing: 4) {
                        Circle()
                            .fill((engine.mode == .running || engine.mode == .done) ? palette.signal : Color.clear)
                            .frame(width: 4, height: 4)
                            .shadow(color: (engine.mode == .running || engine.mode == .done) ? palette.signalGlow : .clear, radius: 3)
                        Text(statusLabel)
                            .font(.system(size: dialSize * 0.06, weight: .semibold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundColor(palette.dialMuted)
                    }
                    .offset(y: -dialSize * 0.05)

                    // Hero Dead-Center Time
                    heroTimeView(dialSize: dialSize)
                        .scaleEffect(engine.digitBumpState == 2 ? 1.08 : (engine.digitBumpState == 1 ? 1.04 : 1.0))
                        .animation(.easeOut(duration: 0.09), value: engine.digitBumpState)

                    // Strictly 2-Purpose Tension Gauge (Running Lock Guard + 4 Preset Detents ONLY)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(palette.signal)
                            .frame(width: max(0, 34 * CGFloat(engine.tensionRatio)))
                    }
                    .frame(width: 34, height: 2.2)
                    .opacity(engine.isTensionVisible ? 1 : 0)
                    .padding(.top, 5)

                    // Bottom Subtle Sub-Readout
                    Text(subReadoutLabel)
                        .font(.system(size: dialSize * 0.07, weight: .medium, design: .monospaced))
                        .foregroundColor(palette.dialMuted)
                        .padding(.top, 3)
                }
            }
            .opacity(engine.mode == .paused ? 0.58 : 1.0)
            .rotationEffect(.degrees(engine.screenCounterZ))
        }
        .frame(width: dialSize, height: dialSize)
        .contentShape(Circle())
        .onTapGesture {
            if engine.drawerCollapseProgress >= EdgeDrawerGeometry.collapsedScrollBlockProgress {
                onRevealDrawer()
                return
            }
            onFocusRequest()
            engine.pressClutchDown()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                engine.handleDialTap(now: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    @ViewBuilder
    private func heroTimeView(dialSize: Double) -> some View {
        let digitColor = engine.digitBumpState == 2 ? palette.signal : palette.dialDigit
        if engine.mode == .idle && engine.idleDisplay == .clock {
            HStack(spacing: 0) {
                Text(String(format: "%02d", engine.wallHour))
                Text(":")
                    .opacity(engine.wallSecond % 2 == 0 ? 1.0 : 0.32)
                    .animation(.easeInOut(duration: 0.35), value: engine.wallSecond)
                Text(String(format: "%02d", engine.wallMinute))
            }
            .font(.system(size: dialSize * 0.245, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundColor(digitColor)
        } else if engine.mode == .idle {
            let zMin = engine.bezelPresets[engine.zenithFaceIdx]
            Text(zMin == 0 ? "00:00" : String(format: "%02d:00", zMin))
                .font(.system(size: dialSize * 0.245, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(digitColor)
        } else if engine.isStopwatch {
            if engine.mode == .adjusting {
                Text("∞")
                    .font(.system(size: dialSize * 0.30, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.signal)
            } else {
                Text(engine.formattedStopwatch(engine.elapsedSeconds))
                    .font(.system(size: dialSize * 0.245, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(digitColor)
            }
        } else {
            Text(engine.formattedMMSS(engine.remainingSeconds))
                .font(.system(size: dialSize * 0.245, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(digitColor)
        }
    }

    private func computeLitTeeth() -> (isClock: Bool, litCount: Int) {
        if engine.mode == .idle && engine.idleDisplay == .clock {
            return (true, 0)
        }
        if engine.isStopwatch {
            switch engine.mode {
            case .idle:      return (false, 0)
            case .adjusting: return (false, 60)
            case .done:      return (false, 0)
            case .running, .paused:
                let secMod = Int(floor(engine.elapsedSeconds)) % 60
                return (false, secMod == 0 && engine.elapsedSeconds >= 1 ? 60 : max(1, secMod))
            }
        }
        switch engine.mode {
        case .idle:
            return (false, engine.bezelPresets[engine.zenithFaceIdx])
        case .adjusting:
            return (false, max(1, min(60, Int(round(engine.remainingSeconds / 60.0)))))
        case .done:
            return (false, 0)
        case .running, .paused:
            let frac = engine.totalSeconds > 0 ? (engine.remainingSeconds / engine.totalSeconds) : 0
            return (false, max(frac > 0 ? 1 : 0, Int(round(frac * 60.0))))
        }
    }

    private var statusLabel: String {
        switch engine.mode {
        case .idle:      return engine.idleDisplay == .clock ? "NEUTRAL" : "READY"
        case .adjusting:
            if engine.isStopwatch { return "∞ STOPWATCH" }
            let m = engine.currentMinuteReadout
            return engine.detentMinutes.contains(m) ? String(format: "DETENT %02dM", m) : "WINDING"
        case .running:
            if engine.isStopwatch {
                return engine.elapsedSeconds >= 3600 ? "UP · HRS" : "COUNT UP"
            }
            return "LOCKED"
        case .paused:    return "PINNED"
        case .done:      return "COMPLETE"
        }
    }

    private var subReadoutLabel: String {
        if engine.mode == .idle && engine.idleDisplay == .clock {
            let zMin = engine.bezelPresets[engine.zenithFaceIdx]
            return zMin == 0 ? "∞ READY" : String(format: "%02dM READY", zMin)
        }
        return engine.formattedWallClock
    }
}

// MARK: - Custom Shapes & Textures
private struct EdgeDrawerClipShape: Shape {
    let edge: DockEdge?
    let preset: WidgetSizePreset

    func path(in rect: CGRect) -> Path {
        guard let edge else {
            return Path(rect)
        }
        let clip = EdgeDrawerGeometry.visibleClipRectSwiftUI(edge: edge, preset: preset)
        return Path(CGRect(x: clip.minX, y: clip.minY, width: clip.width, height: clip.height))
    }
}

private struct WoodGrainOverlay: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            var idx = 0
            while y < size.height {
                let h: CGFloat = (idx % 3 == 0) ? 2.0 : 3.5
                let color: Color = (idx % 2 == 0)
                    ? Color(hex: 0xFFE0B6, alpha: 0.032)
                    : Color(hex: 0x100904, alpha: 0.068)
                var path = Path()
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: h))
                ctx.fill(path, with: .color(color))
                y += h + 2.5
                idx += 1
            }
        }
        .allowsHitTesting(false)
    }
}
