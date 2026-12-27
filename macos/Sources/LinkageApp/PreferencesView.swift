import SwiftUI
import LinkageCore

struct PreferencesView: View {
    @ObservedObject var engine: TimerEngine
    let sound: SoundEngine
    var onWindowLayerChanged: (WindowLayerMode) -> Void
    var onSizeChanged: () -> Void
    var onEdgeDrawerChanged: (Bool) -> Void
    var onCenterWidget: () -> Void
    var onQuit: () -> Void

    @State private var presetStrings: [String] = ["30", "60", "5", "15"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LINKAGE // 桌面机械时计")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.primary)
                        Text("单击表盘暂停 · 双击表盘切时钟 · 聚焦 1–4 换挡")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { !engine.soundMuted },
                        set: { enabled in
                            engine.soundMuted = !enabled
                            sound.muted = engine.soundMuted
                            engine.onSettingsChanged?()
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help("总音效开关")
                }

                Divider()

                // Prominent Window Layer Mode right at the top of the Menu Bar Control Center!
                sectionHeader("显示模式（桌面组件 / 悬浮窗）")
                Picker("", selection: Binding(
                    get: { engine.windowLayer },
                    set: { v in
                        engine.windowLayer = v
                        onWindowLayerChanged(v)
                        engine.onSettingsChanged?()
                    }
                )) {
                    ForEach(WindowLayerMode.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                // 6 Industrial Themes
                sectionHeader("外观主题（6 款）")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(InstrumentTheme.allCases) { t in
                        let selected = engine.theme == t
                        Button {
                            engine.theme = t
                            sound.handle(.keyDown(heavy: false))
                            engine.onSettingsChanged?()
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(ThemePalette.forTheme(t).signal)
                                    .frame(width: 8, height: 8)
                                Text(t.displayName)
                                    .font(.system(size: 11, weight: selected ? .semibold : .regular, design: .monospaced))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()

                // Channel 1: Scroll Sound + Optional Gentle Scale
                sectionHeader("① 滚轮拨动音色 & 音阶开关")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    ForEach(ScrollSoundProfile.allCases) { p in
                        chipButton(title: p.displayName, selected: engine.scrollSound == p) {
                            engine.scrollSound = p
                            sound.scrollSound = p
                            sound.auditionScrollSequence()
                            engine.onSettingsChanged?()
                        }
                    }
                }
                Picker("", selection: Binding(
                    get: { engine.scrollScaleEnabled },
                    set: { v in
                        engine.scrollScaleEnabled = v
                        sound.scrollScaleEnabled = v
                        sound.auditionScrollSequence()
                        engine.onSettingsChanged?()
                    }
                )) {
                    Text("音阶变调: 开（柔和）").tag(true)
                    Text("音阶变调: 关（固定）").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                // Channel 2: Preset Sound
                sectionHeader("② 切换预设 / 到达设定点声响")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    ForEach(PresetSoundProfile.allCases) { p in
                        chipButton(title: p.displayName, selected: engine.presetSound == p) {
                            engine.presetSound = p
                            sound.presetSound = p
                            sound.playPresetSound(presetMin: 30)
                            engine.onSettingsChanged?()
                        }
                    }
                }

                // Channel 3: Alarm Ringtone
                sectionHeader("③ 倒计时结束响铃音效")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    ForEach(AlarmSoundProfile.allCases) { a in
                        chipButton(title: a.displayName, selected: engine.alarmSound == a) {
                            engine.alarmSound = a
                            sound.alarmSound = a
                            sound.playAlarmSound()
                            engine.onSettingsChanged?()
                        }
                    }
                }

                Divider()

                // Custom 4-Side Presets (0 or ∞ = Stopwatch!)
                HStack {
                    sectionHeader("自定义 4 边预设（1–60 分，填 0 为 ∞ 正向）")
                    Spacer()
                    Button("恢复默认") {
                        engine.resetDefaultPresets()
                        syncPresetStrings()
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.link)
                }
                HStack(spacing: 8) {
                    let labels = ["TOP", "RIGHT", "BTM", "LEFT"]
                    ForEach(0..<4, id: \.self) { idx in
                        VStack(spacing: 3) {
                            Text(labels[idx])
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(.secondary)
                            TextField("", text: Binding(
                                get: { idx < presetStrings.count ? presetStrings[idx] : "30" },
                                set: { newVal in
                                    if idx < presetStrings.count { presetStrings[idx] = newVal }
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .onSubmit { commitPreset(idx) }
                        }
                    }
                    Button("应用") {
                        for idx in 0..<4 { commitPreset(idx) }
                    }
                    .controlSize(.small)
                    .padding(.top, 14)
                }

                Divider()

                // Size, Variant, Wheel Direction, Haptics
                sectionHeader("尺寸、回正与手感")

                Picker("回正稳态", selection: Binding(
                    get: { engine.motionVariant },
                    set: { v in
                        engine.motionVariant = v
                        engine.onSettingsChanged?()
                    }
                )) {
                    ForEach(MotionVariant.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                Picker("尺寸", selection: Binding(
                    get: { engine.sizePreset },
                    set: { v in
                        engine.sizePreset = v
                        onSizeChanged()
                        engine.onSettingsChanged?()
                    }
                )) {
                    ForEach(WidgetSizePreset.allCases) { s in
                        Text(s.displayName).tag(s)
                    }
                }
                .pickerStyle(.segmented)

                Picker("空挡显示", selection: Binding(
                    get: { engine.idleDisplay },
                    set: { v in
                        engine.idleDisplay = v
                        engine.onSettingsChanged?()
                    }
                )) {
                    ForEach(IdleDisplayMode.allCases) { d in
                        Text(d.displayName).tag(d)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Toggle("反转滚轮方向", isOn: Binding(
                        get: { engine.wheelInverted },
                        set: { v in engine.wheelInverted = v; engine.onSettingsChanged?() }
                    ))
                    .font(.system(size: 11.5))
                    Spacer()
                    Toggle("触控板真震动", isOn: Binding(
                        get: { engine.hapticsEnabled },
                        set: { v in
                            engine.hapticsEnabled = v
                            sound.hapticsEnabled = v
                            engine.onSettingsChanged?()
                        }
                    ))
                    .font(.system(size: 11.5))
                }

                Toggle("贴边自动收起（四边抽屉）", isOn: Binding(
                    get: { engine.edgeDrawerEnabled },
                    set: { v in
                        engine.edgeDrawerEnabled = v
                        onEdgeDrawerChanged(v)
                        engine.onSettingsChanged?()
                    }
                ))
                .font(.system(size: 11.5))

                Divider()

                // Footer Utility Row
                HStack(spacing: 8) {
                    Button("模拟剩余 4s") { engine.triggerTest4Seconds() }
                        .controlSize(.small)
                    Button("回空挡") { engine.returnToNeutral() }
                        .controlSize(.small)
                    Button("居中") { onCenterWidget() }
                        .controlSize(.small)
                    Spacer()
                    Button("退出") { onQuit() }
                        .controlSize(.small)
                }
            }
            .padding(14)
        }
        .scrollContentBackground(.hidden)
        .frame(width: 344, height: 550)
        .onAppear { syncPresetStrings() }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundColor(.secondary)
    }

    private func chipButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: selected ? .semibold : .regular, design: .monospaced))
                .foregroundColor(.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(selected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func syncPresetStrings() {
        presetStrings = engine.bezelPresets.map { $0 == 0 ? "∞" : String($0) }
    }

    private func commitPreset(_ idx: Int) {
        guard idx < presetStrings.count else { return }
        let raw = presetStrings[idx].trimmingCharacters(in: .whitespaces)
        if raw == "∞" || raw == "0" {
            engine.updateCustomPreset(faceIdx: idx, minutes: 0)
            syncPresetStrings()
            return
        }
        guard let v = Int(raw) else {
            syncPresetStrings()
            return
        }
        engine.updateCustomPreset(faceIdx: idx, minutes: v)
        syncPresetStrings()
    }
}
