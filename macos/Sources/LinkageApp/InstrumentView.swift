import SwiftUI
import LinkageCore

struct InstrumentView: View {
    @ObservedObject var engine: TimerEngine
    var onBeginWindowDrag: () -> Void
    var onMoveWindowDrag: (CGSize) -> Void
    var onEndWindowDrag: () -> Void
    var onFocusRequest: () -> Void

    @State private var isDraggingWindow = false
    @State private var lastDragX: CGFloat = 0

    private var palette: ThemePalette {
        ThemePalette.forTheme(engine.theme)
    }

    var body: some View {
        let size = engine.sizePreset.chassisSize
        let dialSize = engine.sizePreset.dialSize
        let radius = engine.sizePreset.cornerRadius

        VStack(spacing: 12) {
            ZStack(alignment: .top) {
                // Main CNC Squircle Instrument
                ZStack {
                    // Rotating CNC Chassis
                    ZStack {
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
                            .shadow(
                                color: Color.black.opacity(engine.dragLift > 0.2 ? 0.42 : 0.34),
                                radius: engine.dragLift > 0.2 ? 22 : 14,
                                x: 0,
                                y: engine.dragLift > 0.2 ? 12 : 7
                            )

                        // 4 Micro Corner Precision Pins
                        cornerPins(size: size)

                        // 4 Laser-Etched Symmetric Bezel Gear Numbers
                        ForEach(0..<4, id: \.self) { idx in
                            bezelEdgeButton(faceIdx: idx, chassisSize: size)
                        }

                        // Recessed Circular Matte OLED Dial (Central Push-Clutch)
                        dialFace(dialSize: dialSize)
                            .scaleEffect(engine.isClutchPressed ? 0.965 : 1.0)
                            .animation(.easeOut(duration: 0.06), value: engine.isClutchPressed)
                    }
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(engine.shellRollZ))
                }
                .padding(.top, 14)

                // Top 12-o'clock Mechanical Locking Plunger (Plunges DOWN to Pause!)
                topPlungerAssembly()
            }
            .scaleEffect(1.0 + engine.dragLift * 0.035 - engine.pressDepth * 0.035)
            .offset(y: engine.bounceY - engine.dragLift * 6 + engine.pressDepth * 3.5)
            .rotationEffect(.degrees(engine.dragSwayZ + engine.strainZ))
            .rotation3DEffect(.degrees(engine.hoverTiltX), axis: (x: 1, y: 0, z: 0))
            .rotation3DEffect(.degrees(engine.hoverTiltY), axis: (x: 0, y: 1, z: 0))
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { val in
                        if !isDraggingWindow {
                            isDraggingWindow = true
                            lastDragX = val.translation.width
                            engine.cancelClutchPressWithoutToggle()
                            engine.targetDragLift = 1.0
                            onBeginWindowDrag()
                        }
                        let vx = val.translation.width - lastDragX
                        lastDragX = val.translation.width
                        engine.targetDragSwayZ = max(-10, min(10, Double(vx) * 0.45))
                        onMoveWindowDrag(val.translation)
                    }
                    .onEnded { _ in
                        isDraggingWindow = false
                        engine.targetDragLift = 0
                        engine.targetDragSwayZ = 0
                        onEndWindowDrag()
                    }
            )

            // Ephemeral Contextual Pills (Zero permanent clutter!)
            ephemeralStack()
                .frame(height: 54, alignment: .top)
        }
        .padding(.horizontal, 36)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.clear)
    }

    // MARK: - Top 12-o'clock Mechanical Locking Plunger
    private func topPlungerAssembly() -> some View {
        let rodOffset: CGFloat = {
            if engine.mode == .paused { return 9 }
            if engine.isClutchPressed { return 5 }
            return 0
        }()
        let capActive = engine.isZenithAligned || engine.mode == .paused
        let capWidth: CGFloat = engine.mode == .paused ? 22 : (engine.isCustomRatchet ? 14 : 20)

        return ZStack(alignment: .top) {
            // Milled Collar flush on top edge
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(palette.plungerCollar)
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(engine.mode == .paused ? palette.signal : palette.chassisBorder, lineWidth: 1)
                )
                .frame(width: 24, height: 6)
                .offset(y: 11)

            // Recessed Gate Slot (visible when pin plunges down)
            if engine.mode == .paused {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.black.opacity(0.68), Color.black.opacity(0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(palette.signalSoft, lineWidth: 1)
                    )
                    .frame(width: 24, height: 9)
                    .offset(y: 15)
            }

            // Moving Plunger Rod (Cap + Fluted Metallic Stem + Locking Bolt Tip)
            VStack(spacing: 0) {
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
                    .frame(width: 9, height: 7)

                if engine.mode == .paused {
                    PlungerBoltTip()
                        .fill(palette.signal)
                        .frame(width: 9, height: 5)
                }
            }
            .offset(y: rodOffset)
            .animation(.spring(response: 0.18, dampingFraction: 0.72), value: rodOffset)
        }
        .frame(width: 36, height: 28)
        .contentShape(Rectangle())
        .onTapGesture {
            onFocusRequest()
            engine.pressClutchDown()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.055) {
                engine.releaseClutchAndToggle(now: ProcessInfo.processInfo.systemUptime)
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
    private func bezelEdgeButton(faceIdx: Int, chassisSize: Double) -> some View {
        let isZenith = (faceIdx == engine.zenithFaceIdx) && !engine.isCustomRatchet
        let isFlashed = (engine.lockFlashedFaceIdx == faceIdx)
        let yieldDown: CGFloat = (engine.mode == .paused && isZenith) ? 4.0 : 0.0
        let half = chassisSize / 2
        let offsetAmt = half - 17.5

        let pos: CGPoint = {
            switch faceIdx {
            case 0: return CGPoint(x: 0, y: -offsetAmt + yieldDown)
            case 1: return CGPoint(x: offsetAmt, y: 0)
            case 2: return CGPoint(x: 0, y: offsetAmt)
            default: return CGPoint(x: -offsetAmt, y: 0)
            }
        }()

        let hitW: CGFloat = (faceIdx == 0 || faceIdx == 2) ? 58 : 30
        let hitH: CGFloat = (faceIdx == 0 || faceIdx == 2) ? 30 : 58
        let minVal = faceIdx < engine.bezelPresets.count ? engine.bezelPresets[faceIdx] : 30

        return Text(String(format: "%02d", minVal))
            .font(.system(size: chassisSize * 0.064, weight: isZenith ? .bold : .semibold, design: .monospaced))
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
            onFocusRequest()
            engine.pressClutchDown()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.055) {
                engine.releaseClutchAndToggle(now: ProcessInfo.processInfo.systemUptime)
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
            Text(String(format: "%02d:00", engine.bezelPresets[engine.zenithFaceIdx]))
                .font(.system(size: dialSize * 0.245, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(digitColor)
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
            let m = engine.currentMinuteReadout
            return engine.detentMinutes.contains(m) ? String(format: "DETENT %02dM", m) : "WINDING"
        case .running:   return "LOCKED"
        case .paused:    return "PINNED"
        case .done:      return "COMPLETE"
        }
    }

    private var subReadoutLabel: String {
        if engine.mode == .idle && engine.idleDisplay == .clock {
            return String(format: "%02dM READY", engine.bezelPresets[engine.zenithFaceIdx])
        }
        return engine.formattedWallClock
    }

    // MARK: - Ephemeral Pills (Focused 1-4 Keycaps / Lock Hint / Undo / Complete)
    @ViewBuilder
    private func ephemeralStack() -> some View {
        VStack(spacing: 6) {
            if engine.mode == .done {
                HStack(spacing: 8) {
                    Text("CYCLE COMPLETE")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    Button("05M") {
                        engine.engageGearMinutes(5, now: ProcessInfo.processInfo.systemUptime)
                    }
                    .buttonStyle(EphemeralButtonStyle(accent: palette.signal))
                    Button("NEUTRAL") {
                        engine.returnToNeutral()
                    }
                    .buttonStyle(EphemeralButtonStyle(accent: palette.signal))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(pillBackground)
            } else if let hint = engine.lockHintMessage {
                Text(hint)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(pillBackground)
            } else if let label = engine.undoLabel, let snap = engine.undoSnapshot {
                HStack(spacing: 8) {
                    let prev = snap.mode == .idle ? "NEUTRAL" : engine.formattedMMSS(snap.remainingSeconds)
                    Text("\(label) (\(prev))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                    Button("UNDO [ESC]") {
                        engine.performUndo()
                    }
                    .buttonStyle(EphemeralButtonStyle(accent: palette.signal))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(pillBackground)
            } else if engine.isFocused {
                // Focused 1–4 Mechanical Keycaps (1:1 synced with 4 bezel presets!)
                HStack(spacing: 5) {
                    let gears = engine.sortedKeyGears
                    ForEach(0..<4, id: \.self) { idx in
                        let val = gears[idx]
                        let isActive = engine.mode != .idle && engine.currentMinuteReadout == val
                        let isPressed = engine.pressedKeyIndices.contains(idx)

                        HStack(spacing: 4) {
                            Text("\(idx + 1)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundColor(isActive ? palette.signal : Color.white.opacity(0.55))
                            Text(String(format: "%02d", val))
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(isActive ? .white : Color.white.opacity(0.84))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(hex: 0x25282F), Color(hex: 0x17191E)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(isActive || isPressed ? palette.signal : Color.white.opacity(0.14), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.75), radius: 0, x: 0, y: isPressed ? 0 : 3)
                        .offset(y: isPressed ? 3 : 0)
                        .animation(.easeOut(duration: 0.055), value: isPressed)
                        .onTapGesture {
                            engine.keyGearDown(index: idx, now: ProcessInfo.processInfo.systemUptime)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.075) {
                                engine.keyGearUp(index: idx)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.top, 5)
                .padding(.bottom, 7)
                .background(pillBackground)
            }
        }
    }

    private var pillBackground: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color(hex: 0x0E1014).opacity(0.88))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.32), radius: 10, x: 0, y: 4)
    }
}

// MARK: - Custom Shapes & Textures
private struct PlungerBoltTip: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX * 0.78, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX * 0.22, y: rect.maxY))
        p.closeSubpath()
        return p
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

private struct EphemeralButtonStyle: ButtonStyle {
    let accent: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(accent.opacity(configuration.isPressed ? 0.35 : 0.2))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(accent, lineWidth: 1)
            )
    }
}
