#!/usr/bin/env python3
"""
LINKAGE Mechanical Sound Synthesizer (Pure Python Stdlib -> 48kHz 16-bit WAV + Web Bank)

Generates real studio-clean WAV samples in `audio/sfx/` for seamless reuse in both:
  1) The Web prototype (via auto-generated `js/sfx-bank.js`, works over file:// with zero CORS!)
  2) The future macOS native Swift app (drop `audio/sfx/*.wav` straight into Xcode Bundle!)

Channels:
  1. scroll_*  : Scroll wheel / ratchet tick profiles (mahjong, raindrop, wood-deep, classic, combo scales)
  2. preset_*  : Independent preset switch / landmark arrival sounds (fortnite-hit, desk-thud, desk-chord, heavy-latch, piano-lock)
  3. alarm_*   : Timer completion ringtones (warm-bell, desk-knock, marimba-3, lab-beep)
  4. mech_*    : Shared mechanical linkage actions (key down/up, plunger insert/pop, locked recoil, desk settle)
"""

from __future__ import annotations

import base64
import io
import json
import math
import os
import random
import struct
import wave
from pathlib import Path

SR = 48000
ROOT = Path(__file__).resolve().parent.parent
SFX_DIR = ROOT / "audio" / "sfx"
BANK_JS = ROOT / "js" / "sfx-bank.js"


# =====================================================================
# DSP PRIMITIVES (Pure Python 2-pole Biquad Filters + Smooth Envelopes)
# =====================================================================
def make_silence(dur: float) -> list[float]:
    return [0.0] * max(1, int(SR * dur))


def mix_into(dst: list[float], src: list[float], offset_sec: float = 0.0, gain: float = 1.0) -> None:
    start = int(offset_sec * SR)
    needed = start + len(src)
    if needed > len(dst):
        dst.extend([0.0] * (needed - len(dst)))
    for i, s in enumerate(src):
        idx = start + i
        if idx >= 0:
            dst[idx] += s * gain


def biquad_filter(samples: list[float], mode: str, freq: float, q: float = 1.2) -> list[float]:
    """Smooth 2-pole RBJ biquad filter ('lowpass' or 'bandpass')."""
    w0 = 2.0 * math.pi * min(freq, SR * 0.45) / SR
    cos_w = math.cos(w0)
    sin_w = math.sin(w0)
    alpha = sin_w / (2.0 * max(0.2, q))

    if mode == "lowpass":
        b0 = (1.0 - cos_w) * 0.5
        b1 = 1.0 - cos_w
        b2 = (1.0 - cos_w) * 0.5
        a0 = 1.0 + alpha
        a1 = -2.0 * cos_w
        a2 = 1.0 - alpha
    elif mode == "bandpass":
        b0 = alpha
        b1 = 0.0
        b2 = -alpha
        a0 = 1.0 + alpha
        a1 = -2.0 * cos_w
        a2 = 1.0 - alpha
    else:
        return list(samples)

    b0 /= a0
    b1 /= a0
    b2 /= a0
    a1 /= a0
    a2 /= a0

    out = [0.0] * len(samples)
    x1 = x2 = y1 = y2 = 0.0
    for i, x0 in enumerate(samples):
        y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        out[i] = y0
        x2, x1 = x1, x0
        y2, y1 = y1, y0
    return out


def filtered_noise(dur: float, freq: float, q: float, vol: float, mode: str = "lowpass", seed: int = 42) -> list[float]:
    rng = random.Random(seed)
    n = max(1, int(SR * dur))
    raw = []
    for i in range(n):
        t = i / n
        env = math.pow(1.0 - t, 2.3)
        # Fast 1.2ms soft attack to prevent digital pop
        att = min(1.0, i / max(1.0, SR * 0.0012))
        raw.append((rng.random() * 2.0 - 1.0) * env * att)
    flt = biquad_filter(raw, mode, freq, q)
    # Normalize slight energy loss on narrow filters while staying warm
    peak = max((abs(v) for v in flt), default=1.0) or 1.0
    scale = vol / max(peak, 0.25)
    return [v * scale for v in flt]


def sine_sweep(start_hz: float, end_hz: float, dur: float, vol: float, attack_ms: float = 2.2) -> list[float]:
    """Pure rounded sine pitch-drop — zero harsh overtones (creamy thock/wood/bell core)."""
    n = max(1, int(SR * dur))
    out = [0.0] * n
    phase = 0.0
    att_samples = max(1.0, SR * (attack_ms / 1000.0))
    ratio = max(20.0, end_hz) / max(20.0, start_hz)
    for i in range(n):
        frac = i / n
        freq = start_hz * math.pow(ratio, frac)
        phase += 2.0 * math.pi * freq / SR
        att = min(1.0, i / att_samples)
        dec = math.exp(-5.4 * frac) * (1.0 - frac)
        out[i] = math.sin(phase) * att * dec * vol
    return out


def triangle_sweep(start_hz: float, end_hz: float, dur: float, vol: float) -> list[float]:
    """Crisp mechanical click body for classic/piano-latch modes."""
    n = max(1, int(SR * dur))
    out = [0.0] * n
    phase = 0.0
    ratio = max(20.0, end_hz) / max(20.0, start_hz)
    for i in range(n):
        frac = i / n
        freq = start_hz * math.pow(ratio, frac)
        phase = (phase + freq / SR) % 1.0
        tri = 4.0 * abs(phase - 0.5) - 1.0
        att = min(1.0, i / max(1.0, SR * 0.0012))
        dec = math.exp(-6.0 * frac) * (1.0 - frac)
        out[i] = tri * att * dec * vol
    return out


def soft_limit(samples: list[float], ceiling: float = 0.92) -> list[float]:
    """Warm analog-style soft tanh limiter."""
    out = []
    for s in samples:
        v = math.tanh(s * 1.15) * ceiling
        out.append(max(-1.0, min(1.0, v)))
    return out


def encode_wav_bytes(samples: list[float]) -> bytes:
    clean = soft_limit(samples)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)  # 16-bit PCM
        wf.setframerate(SR)
        frames = struct.pack(f"<{len(clean)}h", *(int(s * 32767) for s in clean))
        wf.writeframes(frames)
    return buf.getvalue()


# =====================================================================
# SOUND RECIPES
# =====================================================================
def build_muted_desk_thud(chord_freqs: list[float] | None = None) -> list[float]:
    """Warm heavy object set flush onto a thick leather/wool desk mat."""
    buf = make_silence(0.18)
    # Primary flush desk-mat contact
    mix_into(buf, filtered_noise(0.026, 520, 1.1, 0.34, "lowpass", seed=101), 0.0)
    mix_into(buf, sine_sweep(138, 46, 0.078, 0.52, attack_ms=2.8), 0.0)
    mix_into(buf, sine_sweep(285, 108, 0.036, 0.22, attack_ms=2.0), 0.0)
    # Subtle secondary base settle 44ms later
    mix_into(buf, filtered_noise(0.016, 380, 1.0, 0.11, "lowpass", seed=102), 0.044)
    mix_into(buf, sine_sweep(104, 44, 0.045, 0.16, attack_ms=2.2), 0.044)
    if chord_freqs:
        norm = 0.12 / math.sqrt(len(chord_freqs))
        for idx, f in enumerate(chord_freqs):
            mix_into(buf, sine_sweep(f * 1.015, f * 0.99, 0.105, norm, attack_ms=3.0), idx * 0.008)
    return buf


def build_all_samples() -> dict[str, list[float]]:
    samples: dict[str, list[float]] = {}

    # ----- CHANNEL 1: SCROLL / RATCHET BASE SAMPLES -----
    # (Combo modes pitch-shift these cleanly via Web Audio playbackRate for zero-artifact musicality!)
    # 1) Mahjong Creamy Thock (up / down)
    for tag, cut, f1, f2, seed in [
        ("scroll_mahjong_up", 900, 445, 138, 11),
        ("scroll_mahjong_dn", 740, 380, 114, 12),
    ]:
        b = make_silence(0.055)
        mix_into(b, filtered_noise(0.014, cut, 1.35, 0.28, "lowpass", seed=seed), 0.0)
        mix_into(b, sine_sweep(f1, f2, 0.030, 0.34, attack_ms=2.0), 0.0)
        mix_into(b, sine_sweep(172, 62, 0.038, 0.22, attack_ms=2.4), 0.0)
        samples[tag] = b

    # 2) Mahjong Combo Base (warm rounded marimba-mahjong hybrid tuned to C4=261.63Hz; pitched smoothly by playbackRate)
    b = make_silence(0.068)
    mix_into(b, filtered_noise(0.014, 860, 1.3, 0.24, "lowpass", seed=15), 0.0)
    mix_into(b, sine_sweep(261.63 * 1.15, 261.63 * 0.96, 0.050, 0.30, attack_ms=2.2), 0.0)
    mix_into(b, sine_sweep(156, 60, 0.038, 0.18, attack_ms=2.4), 0.0)
    samples["scroll_mahjong_combo_base"] = b

    # 3) Hifi Raindrop / Stone-Tok (up / down)
    for tag, cut, f1, f2, seed in [
        ("scroll_raindrop_up", 1120, 585, 232, 21),
        ("scroll_raindrop_dn", 940, 505, 192, 22),
    ]:
        b = make_silence(0.048)
        mix_into(b, filtered_noise(0.011, cut, 1.6, 0.24, "lowpass", seed=seed), 0.0)
        mix_into(b, sine_sweep(f1, f2, 0.024, 0.30, attack_ms=1.6), 0.0)
        mix_into(b, sine_sweep(255, 106, 0.028, 0.18, attack_ms=2.0), 0.0)
        samples[tag] = b

    # 4) Deep Oiled Walnut ("深木极闷")
    for tag, cut, f1, f2, seed in [
        ("scroll_wood_up", 510, 280, 90, 31),
        ("scroll_wood_dn", 430, 240, 76, 32),
    ]:
        b = make_silence(0.064)
        mix_into(b, filtered_noise(0.018, cut, 1.05, 0.30, "lowpass", seed=seed), 0.0)
        mix_into(b, sine_sweep(f1, f2, 0.040, 0.38, attack_ms=2.8), 0.0)
        mix_into(b, sine_sweep(126, 46, 0.052, 0.28, attack_ms=3.0), 0.0)
        samples[tag] = b

    # 5) Crisp Harmonic Combo Base (tuned C5=523.25Hz crisp mechanical pawl)
    b = make_silence(0.064)
    mix_into(b, filtered_noise(0.009, 3200, 2.3, 0.22, "bandpass", seed=41), 0.0)
    mix_into(b, triangle_sweep(523.25 * 1.03, 523.25, 0.048, 0.18), 0.0)
    mix_into(b, sine_sweep(1046.5, 1040.0, 0.026, 0.06, attack_ms=1.2), 0.0)
    samples["scroll_harmonic_combo_base"] = b

    # 6) Original Classic Mechanical Ratchet (100% preserved)
    for tag, cut, f1, seed in [
        ("scroll_classic_up", 3700, 1820, 51),
        ("scroll_classic_dn", 3100, 1500, 52),
    ]:
        b = make_silence(0.028)
        mix_into(b, filtered_noise(0.009, cut, 2.5, 0.22, "bandpass", seed=seed), 0.0)
        mix_into(b, triangle_sweep(f1, 640, 0.016, 0.16), 0.0)
        samples[tag] = b

    # ----- CHANNEL 2: PRESET SWITCH / LANDMARK ARRIVAL SAMPLES -----
    # 1) Fortnite-Inspired Weak-Point Landmark Payoff (warm muted hit + mellow low-mid dual-tone confirm, never sharp)
    b = make_silence(0.19)
    mix_into(b, filtered_noise(0.022, 620, 1.25, 0.30, "lowpass", seed=61), 0.0)
    mix_into(b, sine_sweep(154, 50, 0.072, 0.46, attack_ms=2.4), 0.0)
    mix_into(b, sine_sweep(396, 392.00, 0.088, 0.16, attack_ms=2.4), 0.008)
    mix_into(b, sine_sweep(592, 587.33, 0.130, 0.14, attack_ms=2.8), 0.028)
    samples["preset_fortnite_hit"] = b

    # 2) Pure Heavy Muted Desk-Mat Placement ("整点重物放桌垫闷响")
    samples["preset_desk_thud"] = build_muted_desk_thud(None)

    # 3) Muted Desk Placement + Mellow Woody Fifth Chord
    samples["preset_desk_chord"] = build_muted_desk_thud([261.63, 392.00])

    # 4) Heavy Mechanical Groove Latch
    b = make_silence(0.095)
    mix_into(b, filtered_noise(0.015, 2200, 1.8, 0.30, "bandpass", seed=64), 0.0)
    mix_into(b, sine_sweep(158, 58, 0.060, 0.38, attack_ms=2.0), 0.0)
    mix_into(b, filtered_noise(0.010, 1450, 2.2, 0.15, "bandpass", seed=65), 0.024)
    samples["preset_heavy_latch"] = b

    # 5) Crisp Piano-Chord Mechanical Lock
    b = make_silence(0.14)
    mix_into(b, filtered_noise(0.014, 2400, 1.9, 0.26, "bandpass", seed=66), 0.0)
    mix_into(b, sine_sweep(155, 62, 0.054, 0.30, attack_ms=2.0), 0.0)
    for idx, f in enumerate([523.25, 783.99]):
        mix_into(b, triangle_sweep(f, f * 0.996, 0.095, 0.11), idx * 0.007)
    samples["preset_piano_lock"] = b

    # ----- CHANNEL 3: TIMER COMPLETION ALARMS -----
    # 1) Warm Singing-Bowl / Bronze Bell (peaceful, non-startling)
    b = make_silence(2.15)
    for p_idx, (off, base) in enumerate([(0.0, 392.00), (0.72, 523.25)]):
        for m_idx, (mult, amp, dec) in enumerate([(1.0, 0.24, 1.25), (2.0, 0.075, 0.58), (2.98, 0.028, 0.38)]):
            mix_into(b, sine_sweep(base * mult, base * mult * 0.998, dec, amp, attack_ms=16.0), off)
    samples["alarm_warm_bell"] = b

    # 2) Gentle Triple Wood Desk-Knock ("轻叩桌面 咚-咚-咚")
    b = make_silence(0.75)
    for idx, off in enumerate([0.0, 0.23, 0.46]):
        mix_into(b, filtered_noise(0.022, 540, 1.2, 0.28, "lowpass", seed=71 + idx), off)
        mix_into(b, sine_sweep(208 if idx == 2 else 178, 60, 0.078, 0.42, attack_ms=2.4), off)
        mix_into(b, sine_sweep(355, 126, 0.034, 0.18, attack_ms=2.0), off)
    samples["alarm_desk_knock"] = b

    # 3) Warm Woody Marimba Triad
    b = make_silence(1.15)
    for idx, f in enumerate([392.00, 493.88, 587.33, 783.99]):
        off = idx * 0.155
        mix_into(b, filtered_noise(0.011, 760, 1.3, 0.10, "lowpass", seed=81 + idx), off)
        mix_into(b, sine_sweep(f * 1.01, f, 0.36, 0.22, attack_ms=2.5), off)
    samples["alarm_marimba_3"] = b

    # 4) Minimal Lab Digital Watch Double-Beep
    b = make_silence(0.85)
    for off in [0.0, 0.14, 0.46, 0.60]:
        n = int(SR * 0.078)
        tone = []
        for i in range(n):
            t_sec = i / SR
            att = min(1.0, i / (SR * 0.005))
            rel = min(1.0, (n - i) / (SR * 0.012))
            tone.append(math.sin(2.0 * math.pi * 1760.0 * t_sec) * att * rel * 0.14)
        mix_into(b, tone, off)
    samples["alarm_lab_beep"] = b

    # ----- SHARED MECHANICAL LINKAGE ACTIONS (Thocky + Crisp pairs) -----
    # Key Downstroke (Thocky PBT & Crisp)
    b = make_silence(0.065)
    mix_into(b, filtered_noise(0.016, 840, 1.25, 0.26, "lowpass", seed=91), 0.0)
    mix_into(b, sine_sweep(365, 118, 0.034, 0.32, attack_ms=2.0), 0.0)
    mix_into(b, sine_sweep(182, 56, 0.050, 0.20, attack_ms=2.2), 0.0)
    samples["mech_keydown_thock"] = b

    b = make_silence(0.045)
    mix_into(b, filtered_noise(0.012, 1150, 1.3, 0.16, "lowpass", seed=92), 0.0)
    mix_into(b, sine_sweep(480, 205, 0.025, 0.16, attack_ms=1.6), 0.0)
    samples["mech_keyup_thock"] = b

    # Plunger Insert (Pause) & Plunger Pop (Resume)
    b = make_silence(0.18)
    mix_into(b, filtered_noise(0.022, 620, 1.2, 0.18, "lowpass", seed=93), 0.0)
    mix_into(b, build_muted_desk_thud(None), 0.024, 0.92)
    samples["mech_plunger_insert"] = b

    b = make_silence(0.065)
    mix_into(b, filtered_noise(0.014, 980, 1.3, 0.22, "lowpass", seed=94), 0.0)
    mix_into(b, sine_sweep(255, 445, 0.038, 0.22, attack_ms=1.8), 0.0)
    samples["mech_plunger_pop"] = b

    # Locked Mechanical Recoil ("咔-哒" muted stop)
    b = make_silence(0.10)
    for idx, (off, cut, f1, f2) in enumerate([(0.0, 720, 270, 95), (0.042, 540, 210, 74)]):
        mix_into(b, filtered_noise(0.013, cut, 1.4, 0.22, "lowpass", seed=95 + idx), off)
        mix_into(b, sine_sweep(f1, f2, 0.030, 0.26, attack_ms=1.8), off)
    samples["mech_locked_recoil"] = b

    # Subtle elastic strain tick
    samples["mech_strain"] = filtered_noise(0.009, 640, 1.4, 0.09, "lowpass", seed=98)

    # Gentle desk placement settle after dragging widget
    b = make_silence(0.08)
    mix_into(b, filtered_noise(0.018, 440, 1.1, 0.15, "lowpass", seed=99), 0.0)
    mix_into(b, sine_sweep(112, 46, 0.056, 0.24, attack_ms=2.4), 0.0)
    samples["mech_desk_settle"] = b

    return samples


def main() -> None:
    SFX_DIR.mkdir(parents=True, exist_ok=True)
    BANK_JS.parent.mkdir(parents=True, exist_ok=True)

    samples = build_all_samples()
    bank_b64: dict[str, str] = {}
    total_bytes = 0

    for name, data in samples.items():
        wav_bytes = encode_wav_bytes(data)
        total_bytes += len(wav_bytes)
        (SFX_DIR / f"{name}.wav").write_bytes(wav_bytes)
        bank_b64[name] = base64.b64encode(wav_bytes).decode("ascii")

    # Emit offline-ready JS sample bank (works identically on file:// AND http://!)
    js_out = (
        "// Auto-generated by audio/generate_sfx.py — DO NOT EDIT MANUALLY.\n"
        "// Exact same 48kHz 16-bit WAV samples saved in audio/sfx/*.wav for macOS native reuse.\n"
        f"window.LINKAGE_SFX_BANK = {json.dumps(bank_b64, separators=(',', ':'))};\n"
    )
    BANK_JS.write_text(js_out, encoding="utf-8")
    print(f"Generated {len(samples)} WAV files in {SFX_DIR} ({total_bytes / 1024:.1f} KB raw WAV)")
    print(f"Wrote offline Web bank: {BANK_JS} ({len(js_out) / 1024:.1f} KB)")


if __name__ == "__main__":
    main()
