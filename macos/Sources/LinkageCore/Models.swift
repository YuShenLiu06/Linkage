import Foundation

public enum TimerMode: String, Codable, Equatable {
    case idle
    case adjusting
    case running
    case paused
    case done
}

public enum InstrumentTheme: String, CaseIterable, Codable, Identifiable {
    case teObsidian = "te-obsidian"
    case noirGold = "noir-gold"
    case walnutWood = "walnut-wood"
    case braun66 = "braun-66"
    case oscPhosphor = "osc-phosphor"
    case mono00 = "mono-00"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .teObsidian: return "TE-01 黑钛橙"
        case .noirGold: return "NOIR-AU 黑金"
        case .walnutWood: return "WALNUT 实木"
        case .braun66: return "BRAUN-66 铝灰"
        case .oscPhosphor: return "OSC-74 示波绿"
        case .mono00: return "MONO-00 纯黑白"
        }
    }
}

public enum MotionVariant: String, CaseIterable, Codable, Identifiable {
    case tightAll = "tight-all"
    case steadyText = "steady-text"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tightAll: return "A 整体利落"
        case .steadyText: return "B 仅稳文字"
        }
    }
}

public enum ScrollSoundProfile: String, CaseIterable, Codable, Identifiable {
    case mahjong = "mahjong"
    case mahjongWood = "mahjong-wood"
    case raindrop = "raindrop"
    case woodDeep = "wood-deep"
    case pianoClick = "piano-click"
    case classic = "classic"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mahjong: return "麻将闷轴"
        case .mahjongWood: return "木韵闷轴"
        case .raindrop: return "雨滴石子"
        case .woodDeep: return "深木极闷"
        case .pianoClick: return "钢琴卡扣"
        case .classic: return "原版卡扣"
        }
    }
}

public enum PresetSoundProfile: String, CaseIterable, Codable, Identifiable {
    case fortniteHit = "fortnite-hit"
    case deskThud = "desk-thud"
    case deskChord = "desk-chord"
    case heavyLatch = "heavy-latch"
    case pianoLock = "piano-lock"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fortniteHit: return "弱点终结"
        case .deskThud: return "重物落桌"
        case .deskChord: return "落桌和弦"
        case .heavyLatch: return "机械重扣"
        case .pianoLock: return "钢琴卡扣"
        }
    }
}

public enum AlarmSoundProfile: String, CaseIterable, Codable, Identifiable {
    case warmBell = "warm-bell"
    case deskKnock = "desk-knock"
    case marimba3 = "marimba-3"
    case labBeep = "lab-beep"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .warmBell: return "颂钵铜铃"
        case .deskKnock: return "轻叩桌面"
        case .marimba3: return "暖木三音"
        case .labBeep: return "仪器双鸣"
        }
    }
}

public enum IdleDisplayMode: String, CaseIterable, Codable, Identifiable {
    case clock
    case timer

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .clock: return "实时时钟"
        case .timer: return "待机倒计时"
        }
    }
}

public enum WidgetSizePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case small = "sm"
    case medium = "md"
    case large = "lg"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .small: return "S 168"
        case .medium: return "M 208"
        case .large: return "L 248"
        }
    }

    public var chassisSize: Double {
        switch self {
        case .small: return 168
        case .medium: return 208
        case .large: return 248
        }
    }

    public var dialSize: Double {
        switch self {
        case .small: return 110
        case .medium: return 138
        case .large: return 168
        }
    }

    public var cornerRadius: Double {
        switch self {
        case .small: return 30
        case .medium: return 38
        case .large: return 46
        }
    }

    public static let horizontalPadding: Double = 72
    public static let topPadding: Double = 54
    public static let bottomPadding: Double = 80
    public static let plungerHeadroom: Double = 14

    public var panelWidth: Double {
        chassisSize + Self.horizontalPadding * 2
    }

    public var panelHeight: Double {
        chassisSize + Self.plungerHeadroom + Self.topPadding + Self.bottomPadding
    }

    /// True when an AppKit window-local point (bottom-left origin) is inside the visible rounded square chassis.
    public func containsChassisPoint(x: Double, y: Double, panelWidth: Double, panelHeight: Double) -> Bool {
        let minX = (panelWidth - chassisSize) / 2.0
        let minY = Self.bottomPadding
        let maxX = minX + chassisSize
        let maxY = minY + chassisSize
        guard x >= minX, x <= maxX, y >= minY, y <= maxY else { return false }
        let r = cornerRadius
        let dx = max(minX + r - x, 0.0, x - (maxX - r))
        let dy = max(minY + r - y, 0.0, y - (maxY - r))
        return dx * dx + dy * dy <= r * r
    }

    /// True when an AppKit window-local point lies inside the visible chassis or top plunger hitbox.
    public func containsInteractivePoint(x: Double, y: Double, panelWidth: Double, panelHeight: Double) -> Bool {
        if containsChassisPoint(x: x, y: y, panelWidth: panelWidth, panelHeight: panelHeight) {
            return true
        }
        let midX = panelWidth / 2.0
        let chassisTopY = Self.bottomPadding + chassisSize
        return abs(x - midX) <= 13.0 && y >= chassisTopY - 4.0 && y <= chassisTopY + 14.0
    }
}

public enum WindowLayerMode: String, CaseIterable, Codable, Identifiable {
    case desktop
    case floating

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .desktop: return "桌面组件层"
        case .floating: return "置顶悬浮层"
        }
    }
}

public struct UndoSnapshot: Equatable {
    public let mode: TimerMode
    public let isStopwatch: Bool
    public let totalSeconds: Double
    public let remainingSeconds: Double
    public let elapsedSeconds: Double
    public let zenithFaceIdx: Int

    public init(
        mode: TimerMode,
        isStopwatch: Bool = false,
        totalSeconds: Double,
        remainingSeconds: Double,
        elapsedSeconds: Double = 0,
        zenithFaceIdx: Int
    ) {
        self.mode = mode
        self.isStopwatch = isStopwatch
        self.totalSeconds = totalSeconds
        self.remainingSeconds = remainingSeconds
        self.elapsedSeconds = elapsedSeconds
        self.zenithFaceIdx = zenithFaceIdx
    }
}

public struct PersistedSettings: Codable, Equatable {
    public var mode: TimerMode = .idle
    public var isStopwatch: Bool = false
    public var totalSeconds: Double = 30 * 60
    public var remainingSeconds: Double = 30 * 60
    public var elapsedSeconds: Double = 0
    public var zenithFaceIdx: Int = 0
    public var savedAtEpoch: Double = 0
    public var bezelPresets: [Int] = [30, 60, 5, 15]

    public var theme: InstrumentTheme = .noirGold
    public var motionVariant: MotionVariant = .tightAll
    public var scrollSound: ScrollSoundProfile = .mahjong
    public var scrollScaleEnabled: Bool = true
    public var presetSound: PresetSoundProfile = .fortniteHit
    public var alarmSound: AlarmSoundProfile = .warmBell
    public var soundMuted: Bool = false
    public var wheelInverted: Bool = false
    public var idleDisplay: IdleDisplayMode = .clock
    public var sizePreset: WidgetSizePreset = .medium
    public var windowLayer: WindowLayerMode = .desktop
    public var hapticsEnabled: Bool = true
    public var edgeDrawerEnabled: Bool = true
    public var dockedEdge: DockEdge? = nil

    public var windowX: Double?
    public var windowY: Double?

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PersistedSettings()
        mode = try c.decodeIfPresent(TimerMode.self, forKey: .mode) ?? d.mode
        isStopwatch = try c.decodeIfPresent(Bool.self, forKey: .isStopwatch) ?? d.isStopwatch
        totalSeconds = try c.decodeIfPresent(Double.self, forKey: .totalSeconds) ?? d.totalSeconds
        remainingSeconds = try c.decodeIfPresent(Double.self, forKey: .remainingSeconds) ?? d.remainingSeconds
        elapsedSeconds = try c.decodeIfPresent(Double.self, forKey: .elapsedSeconds) ?? d.elapsedSeconds
        zenithFaceIdx = try c.decodeIfPresent(Int.self, forKey: .zenithFaceIdx) ?? d.zenithFaceIdx
        savedAtEpoch = try c.decodeIfPresent(Double.self, forKey: .savedAtEpoch) ?? d.savedAtEpoch
        bezelPresets = try c.decodeIfPresent([Int].self, forKey: .bezelPresets) ?? d.bezelPresets
        theme = try c.decodeIfPresent(InstrumentTheme.self, forKey: .theme) ?? d.theme
        motionVariant = try c.decodeIfPresent(MotionVariant.self, forKey: .motionVariant) ?? d.motionVariant
        scrollSound = try c.decodeIfPresent(ScrollSoundProfile.self, forKey: .scrollSound) ?? d.scrollSound
        scrollScaleEnabled = try c.decodeIfPresent(Bool.self, forKey: .scrollScaleEnabled) ?? d.scrollScaleEnabled
        presetSound = try c.decodeIfPresent(PresetSoundProfile.self, forKey: .presetSound) ?? d.presetSound
        alarmSound = try c.decodeIfPresent(AlarmSoundProfile.self, forKey: .alarmSound) ?? d.alarmSound
        soundMuted = try c.decodeIfPresent(Bool.self, forKey: .soundMuted) ?? d.soundMuted
        wheelInverted = try c.decodeIfPresent(Bool.self, forKey: .wheelInverted) ?? d.wheelInverted
        idleDisplay = try c.decodeIfPresent(IdleDisplayMode.self, forKey: .idleDisplay) ?? d.idleDisplay
        sizePreset = try c.decodeIfPresent(WidgetSizePreset.self, forKey: .sizePreset) ?? d.sizePreset
        windowLayer = try c.decodeIfPresent(WindowLayerMode.self, forKey: .windowLayer) ?? d.windowLayer
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? d.hapticsEnabled
        edgeDrawerEnabled = try c.decodeIfPresent(Bool.self, forKey: .edgeDrawerEnabled) ?? d.edgeDrawerEnabled
        dockedEdge = try c.decodeIfPresent(DockEdge.self, forKey: .dockedEdge)
        windowX = try c.decodeIfPresent(Double.self, forKey: .windowX)
        windowY = try c.decodeIfPresent(Double.self, forKey: .windowY)
    }
}

public enum EngineEffect: Equatable {
    case toothTick(dir: Int, subtle: Bool, scaleIdx: Int)
    case detentSnap(presetMin: Int)
    case bezelEngage(doubleTurn: Bool, presetMin: Int)
    case lockedRecoil
    case strainTick
    case keyDown(heavy: Bool)
    case keyUp(heavy: Bool)
    case plungerInsert
    case plungerPop
    case clutchLock
    case deskSettle
    case alarmComplete
    case hapticTick
    case hapticAlignment
    case hapticLevelChange
}
