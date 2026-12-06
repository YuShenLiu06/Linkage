import SwiftUI
import LinkageCore

struct ThemePalette {
    let chassisStops: [Color]
    let chassisBorder: Color
    let chassisRimHi: Color
    let isWood: Bool

    let bezelText: Color
    let bezelTextZenith: Color

    let dialInner: Color
    let dialOuter: Color
    let dialRingBorder: Color
    let dialDigit: Color
    let dialMuted: Color

    let tickOff: Color
    let tickMajorOff: Color
    let tickOn: Color

    let signal: Color
    let signalGlow: Color
    let signalSoft: Color

    let plungerCollar: Color
    let plungerStemStops: [Color]
    let plungerCapIdle: [Color]
    let plungerCapActive: [Color]

    static func forTheme(_ theme: InstrumentTheme) -> ThemePalette {
        switch theme {
        case .teObsidian:
            return ThemePalette(
                chassisStops: [Color(hex: 0x23252B), Color(hex: 0x15171B), Color(hex: 0x0E0F12)],
                chassisBorder: Color.white.opacity(0.11),
                chassisRimHi: Color.white.opacity(0.15),
                isWood: false,
                bezelText: Color(hex: 0xE4E4E7).opacity(0.36),
                bezelTextZenith: Color(hex: 0xFAFAFA),
                dialInner: Color(hex: 0x0D0E11),
                dialOuter: Color(hex: 0x040405),
                dialRingBorder: Color(hex: 0x1E2026),
                dialDigit: Color(hex: 0xF4F4F5),
                dialMuted: Color(hex: 0xA1A1AA).opacity(0.72),
                tickOff: Color.white.opacity(0.12),
                tickMajorOff: Color.white.opacity(0.26),
                tickOn: Color(hex: 0xF4F4F5),
                signal: Color(hex: 0xFF5A1F),
                signalGlow: Color(hex: 0xFF5A1F).opacity(0.45),
                signalSoft: Color(hex: 0xFF5A1F).opacity(0.18),
                plungerCollar: Color(hex: 0x131519),
                plungerStemStops: [Color(hex: 0x181A20), Color(hex: 0x3A3F4A), Color(hex: 0x131519)],
                plungerCapIdle: [Color(hex: 0x353942), Color(hex: 0x1D2026)],
                plungerCapActive: [Color(hex: 0xFF703D), Color(hex: 0xDF4510)]
            )

        case .noirGold:
            return ThemePalette(
                chassisStops: [Color(hex: 0x1B1916), Color(hex: 0x100F0D), Color(hex: 0x080807)],
                chassisBorder: Color(hex: 0xD4AF68).opacity(0.30),
                chassisRimHi: Color(hex: 0xF2DAA6).opacity(0.22),
                isWood: false,
                bezelText: Color(hex: 0xD4AF68).opacity(0.40),
                bezelTextZenith: Color(hex: 0xF0D7A1),
                dialInner: Color(hex: 0x0D0C0A),
                dialOuter: Color(hex: 0x040403),
                dialRingBorder: Color(hex: 0x2B2418),
                dialDigit: Color(hex: 0xF6ECD7),
                dialMuted: Color(hex: 0xD4AF68).opacity(0.66),
                tickOff: Color(hex: 0xD4AF68).opacity(0.14),
                tickMajorOff: Color(hex: 0xD4AF68).opacity(0.30),
                tickOn: Color(hex: 0xE5C687),
                signal: Color(hex: 0xD4AF68),
                signalGlow: Color(hex: 0xD4AF68).opacity(0.42),
                signalSoft: Color(hex: 0xD4AF68).opacity(0.18),
                plungerCollar: Color(hex: 0x161410),
                plungerStemStops: [Color(hex: 0x211C14), Color(hex: 0x52442D), Color(hex: 0x18140E)],
                plungerCapIdle: [Color(hex: 0x4E412B), Color(hex: 0x292216)],
                plungerCapActive: [Color(hex: 0xEBD096), Color(hex: 0xB58D46)]
            )

        case .walnutWood:
            return ThemePalette(
                chassisStops: [Color(hex: 0x4E3524), Color(hex: 0x382418), Color(hex: 0x25170F)],
                chassisBorder: Color(hex: 0xD7B072).opacity(0.30),
                chassisRimHi: Color(hex: 0xF8D7A8).opacity(0.22),
                isWood: true,
                bezelText: Color(hex: 0xEED0A6).opacity(0.46),
                bezelTextZenith: Color(hex: 0xF9E8CA),
                dialInner: Color(hex: 0x130E0B),
                dialOuter: Color(hex: 0x060503),
                dialRingBorder: Color(hex: 0x352417),
                dialDigit: Color(hex: 0xF8EEDD),
                dialMuted: Color(hex: 0xDCBA88).opacity(0.68),
                tickOff: Color(hex: 0xE4C290).opacity(0.16),
                tickMajorOff: Color(hex: 0xE4C290).opacity(0.32),
                tickOn: Color(hex: 0xECD2A6),
                signal: Color(hex: 0xD7A85B),
                signalGlow: Color(hex: 0xD7A85B).opacity(0.44),
                signalSoft: Color(hex: 0xD7A85B).opacity(0.18),
                plungerCollar: Color(hex: 0x271911),
                plungerStemStops: [Color(hex: 0x3C2A17), Color(hex: 0x86663B), Color(hex: 0x2B1D10)],
                plungerCapIdle: [Color(hex: 0x5F462A), Color(hex: 0x392716)],
                plungerCapActive: [Color(hex: 0xECC884), Color(hex: 0xB5863D)]
            )

        case .braun66:
            return ThemePalette(
                chassisStops: [Color(hex: 0xE5E7E2), Color(hex: 0xD4D7D1), Color(hex: 0xC1C5BE)],
                chassisBorder: Color(hex: 0x181C18).opacity(0.16),
                chassisRimHi: Color.white.opacity(0.85),
                isWood: false,
                bezelText: Color(hex: 0x181A18).opacity(0.44),
                bezelTextZenith: Color(hex: 0x111311),
                dialInner: Color(hex: 0x181A1C),
                dialOuter: Color(hex: 0x0B0C0D),
                dialRingBorder: Color(hex: 0x2A2D30),
                dialDigit: Color(hex: 0xF7F7F4),
                dialMuted: Color(hex: 0xBABEB8).opacity(0.72),
                tickOff: Color(hex: 0xF7F7F4).opacity(0.15),
                tickMajorOff: Color(hex: 0xF7F7F4).opacity(0.30),
                tickOn: Color(hex: 0xF7F7F4),
                signal: Color(hex: 0xD97706),
                signalGlow: Color(hex: 0xD97706).opacity(0.40),
                signalSoft: Color(hex: 0xD97706).opacity(0.18),
                plungerCollar: Color(hex: 0xB6BAB3),
                plungerStemStops: [Color(hex: 0x8B9088), Color(hex: 0xCFD2CC), Color(hex: 0x7C8179)],
                plungerCapIdle: [Color(hex: 0xC6CAC3), Color(hex: 0x9FA49C)],
                plungerCapActive: [Color(hex: 0xF59E0B), Color(hex: 0xC96F04)]
            )

        case .oscPhosphor:
            return ThemePalette(
                chassisStops: [Color(hex: 0x161C1A), Color(hex: 0x0E1311), Color(hex: 0x090D0B)],
                chassisBorder: Color(hex: 0x4ADE80).opacity(0.18),
                chassisRimHi: Color(hex: 0x4ADE80).opacity(0.14),
                isWood: false,
                bezelText: Color(hex: 0x86EFAC).opacity(0.36),
                bezelTextZenith: Color(hex: 0x86EFAC),
                dialInner: Color(hex: 0x07120C),
                dialOuter: Color(hex: 0x020604),
                dialRingBorder: Color(hex: 0x13281D),
                dialDigit: Color(hex: 0x86EFAC),
                dialMuted: Color(hex: 0x4ADE80).opacity(0.60),
                tickOff: Color(hex: 0x4ADE80).opacity(0.13),
                tickMajorOff: Color(hex: 0x4ADE80).opacity(0.30),
                tickOn: Color(hex: 0x4ADE80),
                signal: Color(hex: 0x22C55E),
                signalGlow: Color(hex: 0x22C55E).opacity(0.48),
                signalSoft: Color(hex: 0x22C55E).opacity(0.18),
                plungerCollar: Color(hex: 0x0F1613),
                plungerStemStops: [Color(hex: 0x121C18), Color(hex: 0x284236), Color(hex: 0x0D1411)],
                plungerCapIdle: [Color(hex: 0x21382D), Color(hex: 0x12211A)],
                plungerCapActive: [Color(hex: 0x4ADE80), Color(hex: 0x16A34A)]
            )

        case .mono00:
            return ThemePalette(
                chassisStops: [Color(hex: 0x1B1B1D), Color(hex: 0x111113), Color(hex: 0x0B0B0C)],
                chassisBorder: Color.white.opacity(0.14),
                chassisRimHi: Color.white.opacity(0.18),
                isWood: false,
                bezelText: Color.white.opacity(0.32),
                bezelTextZenith: Color.white,
                dialInner: Color(hex: 0x0A0A0B),
                dialOuter: Color(hex: 0x020203),
                dialRingBorder: Color(hex: 0x222226),
                dialDigit: Color.white,
                dialMuted: Color(hex: 0xD4D4D8).opacity(0.62),
                tickOff: Color.white.opacity(0.12),
                tickMajorOff: Color.white.opacity(0.26),
                tickOn: Color.white,
                signal: Color(hex: 0xE4E4E7),
                signalGlow: Color.white.opacity(0.32),
                signalSoft: Color.white.opacity(0.15),
                plungerCollar: Color(hex: 0x141416),
                plungerStemStops: [Color(hex: 0x1B1B1E), Color(hex: 0x42424A), Color(hex: 0x141416)],
                plungerCapIdle: [Color(hex: 0x3A3A40), Color(hex: 0x202024)],
                plungerCapActive: [Color(hex: 0xF4F4F5), Color(hex: 0xA1A1AA)]
            )
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
