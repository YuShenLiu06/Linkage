(() => {
  'use strict';

  /* ==============================================================
     1. CONFIGURATION
     ============================================================== */
  const DEFAULT_BEZEL_FACES = [30, 60, 5, 15];
  // Dynamic 4 symmetric bezel edges: [Top=0, Right=1, Bottom=2, Left=3]
  let BEZEL_FACES = [...DEFAULT_BEZEL_FACES];
  // Sorted ascending for keyboard 1–4 muscle memory; key 5 is auto-remembered custom duration
  let FIXED_KEY_GEARS = [...BEZEL_FACES].sort((a, b) => a - b);

  const MAX_MIN = 60;
  const MIN_MIN = 1;
  const ENGAGE_IDLE_WAIT_MS = 500; // Wait 0.5s after scroll completely stops before sweep starts
  const ENGAGE_SWEEP_MS = 720;     // Smooth lock-in arc sweep duration after the 0.5s settle
  const BASE_DETENT_DWELL_MS = 200;// Base 0.2s detent hold, scaling up with approach velocity!
  const MAX_DETENT_DWELL_MS = 440; // Upper bound for fast-flick momentum catch
  const DBL_CLICK_MS = 480;
  const MOUSE_BREAKOUT_WINDOW_MS = 720;
  const STORAGE_KEY = 'linkage_mech_proto_v3';

  /* ==============================================================
     2. AUDIO ENGINE (Backed by Python-generated WAVs in audio/sfx/)
     ============================================================== */
  const audio = new window.LinkageAudio();

  /* ==============================================================
     3. DOM REFERENCES
     ============================================================== */
  const stage = document.getElementById('stage');
  const widgetAnchor = document.getElementById('widgetAnchor');
  const widgetMotion = document.getElementById('widgetMotion');
  const cubeShellWrapper = document.getElementById('cubeShellWrapper');
  const cubeShell = document.getElementById('cubeShell');
  const dialRecess = document.getElementById('dialRecess');
  const dialScreen = document.getElementById('dialScreen');
  const ratchetRingGroup = document.getElementById('ratchetRingGroup');
  const lockArc = document.getElementById('lockArc');
  const dialLed = document.getElementById('dialLed');
  const dialStatusText = document.getElementById('dialStatusText');
  const dialTime = document.getElementById('dialTime');
  const dialSub = document.getElementById('dialSub');
  const tensionTrack = document.getElementById('tensionTrack');
  const tensionFill = document.getElementById('tensionFill');

  const menubarLed = document.getElementById('menubarLed');
  const menubarStatus = document.getElementById('menubarStatus');
  const menubarClock = document.getElementById('menubarClock');

  const themeRibbon = document.getElementById('themeRibbon');
  const variantRibbon = document.getElementById('variantRibbon');
  const soundModeBtn = document.getElementById('soundModeBtn');
  const deviceText = document.getElementById('deviceText');
  const labToggleBtn = document.getElementById('labToggleBtn');
  const plungerBtn = document.getElementById('plungerBtn');
  const presetInputs = Array.from(document.querySelectorAll('.preset-num-input'));
  const resetPresetsBtn = document.getElementById('resetPresetsBtn');
  const labDrawer = document.getElementById('labDrawer');
  const testFinishBtn = document.getElementById('testFinishBtn');
  const toNeutralBtn = document.getElementById('toNeutralBtn');
  const centerWidgetBtn = document.getElementById('centerWidgetBtn');

  const mechKeysRack = document.getElementById('mechKeysRack');
  const keycapEls = Array.from(mechKeysRack.querySelectorAll('.mech-keycap'));
  const lockHintPill = document.getElementById('lockHintPill');
  const lockHintText = document.getElementById('lockHintText');
  const audioUnlockPill = document.getElementById('audioUnlockPill');
  const undoPill = document.getElementById('undoPill');
  const undoText = document.getElementById('undoText');
  const undoBtn = document.getElementById('undoBtn');
  const donePill = document.getElementById('donePill');
  const break5Btn = document.getElementById('break5Btn');
  const dismissDoneBtn = document.getElementById('dismissDoneBtn');
  const guideCard = document.getElementById('guideCard');
  const guideCloseBtn = document.getElementById('guideCloseBtn');

  const bezelFaceEls = Array.from(document.querySelectorAll('.bezel-face'));
  const bezelLabelEls = bezelFaceEls.map((el) => el.querySelector('.bezel-face-label'));

  /* ==============================================================
     4. BUILD 60-TOOTH PRECISION MECHANICAL SCALE (SVG)
     ============================================================== */
  const tickEls = [];
  function build60ToothScale() {
    const cx = 100, cy = 100;
    for (let i = 0; i < 60; i++) {
      // 0 is at 12 o'clock (-90deg), going clockwise 6deg per minute/tooth
      const angleDeg = -90 + i * 6;
      const rad = (angleDeg * Math.PI) / 180;
      const isMajor = i % 5 === 0;
      const isQuarter = i % 15 === 0;
      const rOuter = 91;
      const rInner = isQuarter ? 77.5 : (isMajor ? 80 : 84);

      const x1 = cx + rInner * Math.cos(rad);
      const y1 = cy + rInner * Math.sin(rad);
      const x2 = cx + rOuter * Math.cos(rad);
      const y2 = cy + rOuter * Math.sin(rad);

      const line = document.createElementNS('http://www.w3.org/2000/svg', 'line');
      line.setAttribute('x1', x1.toFixed(2));
      line.setAttribute('y1', y1.toFixed(2));
      line.setAttribute('x2', x2.toFixed(2));
      line.setAttribute('y2', y2.toFixed(2));
      line.setAttribute('stroke-width', isQuarter ? '2.2' : (isMajor ? '1.7' : '1.15'));
      line.setAttribute('stroke-linecap', 'butt');
      line.setAttribute('class', 'tick-line');
      ratchetRingGroup.appendChild(line);
      tickEls.push({ el: line, isMajor, isQuarter });
    }
  }
  build60ToothScale();

  /* ==============================================================
     5. APPLICATION, INPUT LINKAGE & PHYSICS STATE
     ============================================================== */
  const state = {
    mode: 'idle',           // 'idle' (Neutral) | 'adjusting' | 'running' (Engaged/Locked) | 'paused' (Disengaged) | 'done'
    totalSeconds: 30 * 60,
    remainingSeconds: 30 * 60,
    fluidMinutes: 30,       // Continuous fractional minute for 1:1 trackpad following!
    zenithFaceIdx: 0,       // 0:30, 1:60, 2:05, 3:15
    lastTickAt: null,

    // Preferences
    theme: 'te-obsidian',
    wallpaper: 'obsidian-grid',
    size: 'md',
    motionVariant: 'tight-all',      // 'tight-all' (Version A) | 'steady-text' (Version B)
    scrollSound: 'mahjong',          // Channel 1: 'mahjong' | 'raindrop' | 'wood-deep' | 'classic'
    scrollScale: 'on',               // Optional gentle scale curve: 'on' | 'off'
    presetSound: 'fortnite-hit',     // Channel 2: preset switch / landmark arrival sound
    alarmSound: 'warm-bell',         // Channel 3: timer completion ringtone
    soundMuted: false,
    inputMode: 'auto',               // 'auto' | 'mouse' | 'trackpad'
    detectedInput: 'mouse',     // Live auto-detected hardware
    wheelInvert: 'standard',    // 'standard' | 'inverted'
    idleDisplay: 'clock',       // 'clock' | 'timer'

    // Scroll streak for piano-scale pitch progression within a single continuous scroll
    scrollStreak: 0,
    lastStepCommitAt: 0,

    // Desktop position
    posX: 0,
    posY: 0,

    // Wheel / Trackpad detector, velocity tracker & detent dwell state
    lastWheelAt: 0,
    lastWheelDir: 0,
    lastWheelDirAt: 0,
    scrollVelocity: 0,         // Smoothed approach speed (0..1 normalized) for adaptive detent dwell!
    rapidStreamCount: 0,
    mouseDwellUntil: 0,
    mouseDetentResist: null,   // { min, dir, at }
    mouseLockResist: null,     // { dir, at }
    tpDetentEscapeAccum: 0,
    tpLockPushAccum: 0,
    tpDwellUntil: 0,
    lastStrainSoundAt: 0,

    // Auto-engage timer
    engageStartAt: 0,
    engageTimerId: null,

    // Running-state bezel double-click protection
    lastLockedBezelClick: null,
    lockHintTimer: null,

    // Undo recovery
    undoSnapshot: null,
    undoHideTimer: null,

    // Physical pressed keys tracking
    heldKeys: new Set(),
  };

  const phys = {
    hoverX: 0, hoverY: 0, targetHoverX: 0, targetHoverY: 0,
    dragSwayZ: 0, targetDragSwayZ: 0, dragLift: 0, targetDragLift: 0,
    strainZ: 0, targetStrainZ: 0,
    pauseTiltX: 0, targetPauseTiltX: 0,
    pressDepth: 0, targetPressDepth: 0, // Physical Z/Y press-down for clutch!

    shellRollZ: 0, targetShellRollZ: 0, shellVelZ: 0,
    screenCounterZ: 0, screenVelZ: 0,

    // Subtle 1:1 fluid visual rotation of the 60-tooth ratchet ring during trackpad glide
    ratchetVisualAngle: 0,
    targetRatchetVisualAngle: 0,

    bounceY: 0, bounceVelY: 0,
  };

  // Detents strictly match ONLY the 4 explicit bezel presets (never polluted by transient memoryMin!)
  function getAllDetentMinutes() {
    return Array.from(new Set(FIXED_KEY_GEARS)).sort((a, b) => a - b);
  }

  /* ==============================================================
     6. PERSISTENCE
     ============================================================== */
  function clampPosX(x) { const h = window.innerWidth / 2 - 130; return Math.max(-h, Math.min(h, x)); }
  function clampPosY(y) { const h = window.innerHeight / 2 - 140; return Math.max(-h + 22, Math.min(h - 20, y)); }

  function syncPresetsToDOM() {
    FIXED_KEY_GEARS = [...BEZEL_FACES].sort((a, b) => a - b);
    bezelFaceEls.forEach((el, idx) => {
      const val = BEZEL_FACES[idx];
      el.dataset.min = String(val);
      el.setAttribute('aria-label', `${val} 分钟档`);
      bezelLabelEls[idx].textContent = pad2(val);
    });
    for (let i = 0; i < 4; i++) {
      const span = keycapEls[i]?.querySelector('span');
      if (span) span.textContent = pad2(FIXED_KEY_GEARS[i]);
    }
    presetInputs.forEach((inp, idx) => {
      if (document.activeElement !== inp) inp.value = String(BEZEL_FACES[idx]);
    });
  }

  function saveState() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify({
        mode: state.mode === 'adjusting' ? 'running' : state.mode,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        presets: BEZEL_FACES,
        zenithFaceIdx: state.zenithFaceIdx,
        savedAt: Date.now(),
        posX: state.posX, posY: state.posY,
        theme: state.theme, wallpaper: state.wallpaper, size: state.size,
        motionVariant: state.motionVariant,
        scrollSound: state.scrollSound,
        scrollScale: state.scrollScale,
        presetSound: state.presetSound,
        alarmSound: state.alarmSound,
        soundMuted: state.soundMuted,
        inputMode: state.inputMode, wheelInvert: state.wheelInvert,
        idleDisplay: state.idleDisplay,
      }));
    } catch (_) {}
  }

  function loadState() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const p = JSON.parse(raw);
        if (typeof p.posX === 'number' && typeof p.posY === 'number') {
          state.posX = clampPosX(p.posX); state.posY = clampPosY(p.posY);
        }
        if (Array.isArray(p.presets) && p.presets.length === 4 && p.presets.every((n) => typeof n === 'number' && n >= 1 && n <= 60)) {
          BEZEL_FACES = p.presets.map((n) => Math.round(n));
        }
        if (['te-obsidian', 'noir-gold', 'walnut-wood', 'braun-66', 'osc-phosphor', 'mono-00'].includes(p.theme)) state.theme = p.theme;
        if (['obsidian-grid', 'sequoia-dark', 'studio-light'].includes(p.wallpaper)) state.wallpaper = p.wallpaper;
        if (['sm', 'md', 'lg'].includes(p.size)) state.size = p.size;
        if (['tight-all', 'steady-text'].includes(p.motionVariant)) state.motionVariant = p.motionVariant;
        if (['mahjong', 'mahjong-wood', 'raindrop', 'wood-deep', 'piano-click', 'classic'].includes(p.scrollSound)) {
          state.scrollSound = p.scrollSound;
        }
        if (['on', 'off'].includes(p.scrollScale)) {
          state.scrollScale = p.scrollScale;
        }
        if (['fortnite-hit', 'desk-thud', 'desk-chord', 'heavy-latch', 'piano-lock'].includes(p.presetSound)) {
          state.presetSound = p.presetSound;
        }
        if (['warm-bell', 'desk-knock', 'marimba-3', 'lab-beep'].includes(p.alarmSound)) {
          state.alarmSound = p.alarmSound;
        }
        if (typeof p.soundMuted === 'boolean') state.soundMuted = p.soundMuted;
        if (['auto', 'mouse', 'trackpad'].includes(p.inputMode)) state.inputMode = p.inputMode;
        if (['standard', 'inverted'].includes(p.wheelInvert)) state.wheelInvert = p.wheelInvert;
        if (['clock', 'timer'].includes(p.idleDisplay)) state.idleDisplay = p.idleDisplay;
        if (typeof p.zenithFaceIdx === 'number' && p.zenithFaceIdx >= 0 && p.zenithFaceIdx < 4) {
          state.zenithFaceIdx = p.zenithFaceIdx;
          const a = -state.zenithFaceIdx * 90;
          phys.targetShellRollZ = phys.shellRollZ = a;
          phys.screenCounterZ = -a;
        }
        if (typeof p.totalSeconds === 'number' && p.totalSeconds >= 60) {
          state.totalSeconds = Math.min(MAX_MIN * 60, p.totalSeconds);
        }
        if (typeof p.remainingSeconds === 'number') {
          let rem = p.remainingSeconds;
          if (p.mode === 'running' && typeof p.savedAt === 'number') {
            rem = Math.max(0, rem - Math.floor((Date.now() - p.savedAt) / 1000));
          }
          state.remainingSeconds = rem;
          state.fluidMinutes = Math.max(1, rem / 60);
          if (p.mode === 'running') state.mode = rem > 0 ? 'running' : 'done';
          else if (p.mode === 'paused' && rem > 0) state.mode = 'paused';
          else if (p.mode === 'done') state.mode = 'done';
          else { state.mode = 'idle'; state.remainingSeconds = state.totalSeconds; }
        }
      }
      const q = new URLSearchParams(window.location.search);
      const v = (q.get('variant') || '').toLowerCase();
      if (v === 'a' || v === 'tight-all') state.motionVariant = 'tight-all';
      else if (v === 'b' || v === 'steady-text') state.motionVariant = 'steady-text';
    } catch (_) {}
    syncPresetsToDOM();
  }

  /* ==============================================================
     7. RENDER UI & 60-TOOTH PRECISION SCALE
     ============================================================== */
  function pad2(n) { return String(n).padStart(2, '0'); }
  function fmtMMSS(sec) {
    const s = Math.max(0, Math.ceil(sec));
    return `${pad2(Math.floor(s / 60))}:${pad2(s % 60)}`;
  }
  function getWallClock() {
    const d = new Date();
    return {
      hh: pad2(d.getHours()),
      mm: pad2(d.getMinutes()),
      ss: d.getSeconds(),
      date: `${pad2(d.getMonth() + 1)}.${pad2(d.getDate())}`,
    };
  }

  function updateUI() {
    const wc = getWallClock();
    const clockStr = `${wc.hh}:${wc.mm}`;
    menubarClock.textContent = clockStr;

    const curMin = state.mode === 'adjusting'
      ? Math.round(state.remainingSeconds / 60)
      : Math.round(state.totalSeconds / 60);
    const bezelMatchIdx = BEZEL_FACES.indexOf(curMin);
    const isZenithAligned = (state.mode === 'idle') || (bezelMatchIdx === state.zenithFaceIdx);
    const isCustomRatchet = state.mode !== 'idle' && bezelMatchIdx === -1;

    widgetAnchor.classList.toggle('paused', state.mode === 'paused');
    widgetAnchor.classList.toggle('adjusting', state.mode === 'adjusting');
    widgetAnchor.classList.toggle('done', state.mode === 'done');
    widgetAnchor.classList.toggle('zenith-aligned', isZenithAligned);
    widgetAnchor.classList.toggle('custom-ratchet', isCustomRatchet);

    // No longer tilting backward on pause — top mechanical locking plunger inserts DOWN instead!
    phys.targetPauseTiltX = 0;

    // 4 Bezel Faces Zenith highlight
    bezelFaceEls.forEach((el, idx) => {
      el.classList.toggle('is-zenith', idx === state.zenithFaceIdx && !isCustomRatchet);
    });

    // Dead-center time & minimal status
    dialLed.classList.toggle('on', state.mode === 'running' || state.mode === 'done');

    if (state.mode === 'idle') {
      const zMin = BEZEL_FACES[state.zenithFaceIdx];
      dialStatusText.textContent = state.idleDisplay === 'clock' ? 'NEUTRAL' : 'READY';
      if (state.idleDisplay === 'clock') {
        dialTime.innerHTML = `${wc.hh}<span class="colon-breathe">:</span>${wc.mm}`;
        dialSub.textContent = `${pad2(zMin)}M READY`;
      } else {
        dialTime.textContent = `${pad2(zMin)}:00`;
        dialSub.textContent = clockStr;
      }
    } else {
      dialTime.textContent = fmtMMSS(state.remainingSeconds);
      dialSub.textContent = clockStr;
      if (state.mode === 'adjusting') {
        dialStatusText.textContent = getAllDetentMinutes().includes(curMin) ? `DETENT ${pad2(curMin)}M` : 'WINDING';
      } else if (state.mode === 'running') {
        dialStatusText.textContent = 'LOCKED';
      } else if (state.mode === 'paused') {
        dialStatusText.textContent = 'PINNED';
      } else if (state.mode === 'done') {
        dialStatusText.textContent = 'COMPLETE';
      }
    }

    // 60-Tooth Precision Scale illumination
    if (state.mode === 'idle' && state.idleDisplay === 'clock') {
      tickEls.forEach(({ el, isMajor }, i) => {
        if (i === wc.ss) {
          el.setAttribute('stroke', 'var(--signal)');
          el.setAttribute('opacity', '1');
        } else if (i === (wc.ss + 59) % 60) {
          el.setAttribute('stroke', 'var(--tick-on)');
          el.setAttribute('opacity', '0.35');
        } else {
          el.setAttribute('stroke', isMajor ? 'var(--tick-major-off)' : 'var(--tick-off)');
          el.setAttribute('opacity', '1');
        }
      });
    } else {
      let litTeeth = 0;
      if (state.mode === 'idle') {
        litTeeth = BEZEL_FACES[state.zenithFaceIdx];
      } else if (state.mode === 'adjusting') {
        litTeeth = Math.max(1, Math.min(60, Math.round(state.remainingSeconds / 60)));
      } else if (state.mode === 'done') {
        litTeeth = 0;
      } else {
        const frac = state.totalSeconds > 0 ? state.remainingSeconds / state.totalSeconds : 0;
        litTeeth = Math.max(frac > 0 ? 1 : 0, Math.round(frac * 60));
      }

      tickEls.forEach(({ el, isMajor }, i) => {
        if (i < litTeeth) {
          // Leading edge tooth glows with single signature signal color!
          const isHead = i === litTeeth - 1;
          el.setAttribute('stroke', isHead ? 'var(--signal)' : 'var(--tick-on)');
          el.setAttribute('opacity', isHead ? '1' : '0.88');
        } else {
          el.setAttribute('stroke', isMajor ? 'var(--tick-major-off)' : 'var(--tick-off)');
          el.setAttribute('opacity', '1');
        }
      });
    }

    // Menu bar telemetry
    menubarLed.className = 'led-dot';
    if (state.mode === 'running') {
      menubarLed.classList.add('engaged');
      menubarStatus.textContent = `LOCKED · ${fmtMMSS(state.remainingSeconds)}`;
    } else if (state.mode === 'paused') {
      menubarLed.classList.add('paused');
      menubarStatus.textContent = `PINNED · ${fmtMMSS(state.remainingSeconds)}`;
    } else if (state.mode === 'adjusting') {
      menubarStatus.textContent = `RATCHET · ${fmtMMSS(state.remainingSeconds)}`;
    } else if (state.mode === 'done') {
      menubarLed.classList.add('done');
      menubarStatus.textContent = `COMPLETE · 00:00`;
    } else {
      menubarStatus.textContent = `NEUTRAL · ${clockStr}`;
    }

    // Focused 4-Keycap rack sync (strict 1:1 with the 4 bezel presets)
    const activeKeyIdx = state.mode === 'idle' ? -1 : FIXED_KEY_GEARS.indexOf(curMin);
    keycapEls.forEach((el, idx) => {
      el.classList.toggle('active', idx === activeKeyIdx && state.mode !== 'done');
    });
    updateMechKeysVisibility();
    donePill.classList.toggle('show', state.mode === 'done');

    // Stage & Lab Controls
    stage.dataset.theme = state.theme;
    stage.dataset.wallpaper = state.wallpaper;
    stage.dataset.size = state.size;
    audio.scrollSound = state.scrollSound;
    audio.scrollScale = state.scrollScale;
    audio.presetSound = state.presetSound;
    audio.alarmSound = state.alarmSound;
    audio.muted = state.soundMuted;

    soundModeBtn.textContent = state.soundMuted ? 'SFX: MUTED' : 'SFX: ON';

    const activeEngine = getActiveInputEngine();
    const modeTag = state.inputMode === 'auto' ? 'AUTO' : 'LOCK';
    deviceText.textContent = `${modeTag}: ${activeEngine === 'mouse' ? 'MOUSE' : 'TRACKPAD'}`;

    themeRibbon.querySelectorAll('.theme-tab').forEach((t) => {
      t.classList.toggle('active', t.dataset.theme === state.theme);
    });
    variantRibbon.querySelectorAll('.theme-tab').forEach((t) => {
      t.classList.toggle('active', t.dataset.variant === state.motionVariant);
    });
    document.querySelectorAll('.seg-group').forEach((g) => {
      const k = g.dataset.control;
      g.querySelectorAll('.seg-btn').forEach((b) => {
        b.classList.toggle('active', b.dataset.val === state[k]);
      });
    });
  }

  function bumpDigits(isDetent = false) {
    dialTime.classList.remove('bump', 'detent-hit');
    void dialTime.offsetWidth;
    dialTime.classList.add(isDetent ? 'detent-hit' : 'bump');
    setTimeout(() => dialTime.classList.remove('bump', 'detent-hit'), 150);
  }

  /* ==============================================================
     8. EPHEMERAL PILLS & RECOVERY
     ============================================================== */
  function showAudioUnlockPillIfNeeded() {
    if (!state.soundMuted && !audio.unlocked) audioUnlockPill.classList.add('show');
  }
  function hideAudioUnlockPill() { audioUnlockPill.classList.remove('show'); }
  audio.onUnlock = hideAudioUnlockPill;

  function updateMechKeysVisibility() {
    const focused = document.activeElement === widgetMotion;
    mechKeysRack.classList.toggle('show', focused && state.mode !== 'done');
  }

  function showLockHint(msg) {
    clearTimeout(state.lockHintTimer);
    lockHintText.textContent = msg;
    lockHintPill.classList.add('show');
    state.lockHintTimer = setTimeout(() => lockHintPill.classList.remove('show'), 2200);
  }
  function hideLockHint() { clearTimeout(state.lockHintTimer); lockHintPill.classList.remove('show'); }

  function showUndoPill(label) {
    if (!state.undoSnapshot) return;
    clearTimeout(state.undoHideTimer);
    const prev = state.undoSnapshot.mode === 'idle' ? 'NEUTRAL' : fmtMMSS(state.undoSnapshot.remainingSeconds);
    undoText.textContent = `${label} (PREV ${prev})`;
    undoPill.classList.add('show');
    state.undoHideTimer = setTimeout(() => {
      undoPill.classList.remove('show');
      state.undoSnapshot = null;
    }, 4400);
  }
  function dismissUndoPill() { clearTimeout(state.undoHideTimer); undoPill.classList.remove('show'); }

  function performUndo() {
    if (!state.undoSnapshot) return;
    cancelAutoEngage();
    hideLockHint();
    const s = state.undoSnapshot;
    state.undoSnapshot = null;
    state.mode = s.mode;
    state.totalSeconds = s.totalSeconds;
    state.remainingSeconds = s.remainingSeconds;
    state.fluidMinutes = Math.max(1, s.remainingSeconds / 60);
    state.lastTickAt = performance.now();
    if (typeof s.zenithFaceIdx === 'number') rotateBezelToZenith(s.zenithFaceIdx, false);
    dismissUndoPill();
    audio.playKeyUp(true);
    updateUI();
    saveState();
  }

  function showTension(ratio) {
    tensionTrack.classList.add('visible');
    tensionFill.style.width = `${Math.min(100, Math.round(ratio * 100))}%`;
  }
  function hideTension() {
    tensionTrack.classList.remove('visible');
    tensionFill.style.width = '0%';
  }

  function clearScrollStrain() {
    clearTimeout(state._tpDetentDecay);
    clearTimeout(state._tpWakeReset);
    clearTimeout(state._mTensionTimer);
    phys.targetStrainZ = 0;
    phys.targetRatchetVisualAngle = 0;
    state.tpDetentEscapeAccum = 0;
    state.tpLockPushAccum = 0;
    state.mouseDetentResist = null;
    state.mouseLockResist = null;
    hideTension();
  }

  /* ==============================================================
     9. BEZEL ROTATION & GEAR ENGAGEMENT
     ============================================================== */
  function shortestAngleDelta(faceIdx) {
    const desired = ((-faceIdx * 90) % 360 + 360) % 360;
    const current = ((phys.targetShellRollZ % 360) + 360) % 360;
    let d = desired - current;
    if (d > 180) d -= 360;
    if (d <= -180) d += 360;
    return d;
  }

  function rotateBezelToZenith(faceIdx, withSound = true) {
    if (faceIdx < 0 || faceIdx >= BEZEL_FACES.length) return;
    const delta = shortestAngleDelta(faceIdx);
    phys.targetShellRollZ += delta;
    const doubleTurn = Math.abs(delta) === 180;
    // Restrained micro-impulse instead of wild bounce (Version A ultra-tight, Version B slight weight)
    if (state.motionVariant === 'tight-all') {
      phys.bounceVelY = delta === 0 ? -0.6 : -1.1;
    } else {
      phys.bounceVelY = delta === 0 ? -1.4 : (doubleTurn ? -2.6 : -2.0);
    }
    state.zenithFaceIdx = faceIdx;
    if (withSound) audio.playBezelEngage(doubleTurn, BEZEL_FACES[faceIdx]);
  }

  function engageGearMinutes(targetMin, explicitFaceIdx = null) {
    audio.ensure();
    cancelAutoEngage();
    clearScrollStrain();
    hideLockHint();

    const faceIdx = explicitFaceIdx !== null ? explicitFaceIdx : BEZEL_FACES.indexOf(targetMin);

    if (state.mode === 'running' || state.mode === 'paused') {
      state.undoSnapshot = {
        mode: state.mode,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        zenithFaceIdx: state.zenithFaceIdx,
      };
    } else {
      state.undoSnapshot = null;
      dismissUndoPill();
    }

    state.totalSeconds = targetMin * 60;
    state.remainingSeconds = targetMin * 60;
    state.fluidMinutes = targetMin;
    state.mode = 'running';
    state.lastTickAt = performance.now();

    if (faceIdx !== -1) rotateBezelToZenith(faceIdx, true);
    else {
      phys.bounceVelY = state.motionVariant === 'tight-all' ? -0.9 : -2.0;
      audio.playDetentSnap(targetMin);
    }

    bumpDigits(true);
    updateUI();
    saveState();
    if (state.undoSnapshot) showUndoPill(`${pad2(targetMin)}:00`);
  }

  // Click on one of the 4 Bezel Faces (Single-click in Neutral/Paused; Double-click when Locked/Running!)
  function handleBezelClick(faceIdx) {
    const targetMin = BEZEL_FACES[faceIdx];
    const now = performance.now();

    if (state.mode === 'running') {
      const prev = state.lastLockedBezelClick;
      if (prev && prev.faceIdx === faceIdx && (now - prev.time) <= DBL_CLICK_MS) {
        state.lastLockedBezelClick = null;
        engageGearMinutes(targetMin, faceIdx);
        return;
      }

      // Locked mechanical recoil!
      state.lastLockedBezelClick = { faceIdx, time: now };
      audio.playLockedRecoil();
      const d = shortestAngleDelta(faceIdx);
      const dir = d === 0 ? 1 : Math.sign(d);
      phys.targetStrainZ = dir * 6.5;
      setTimeout(() => { phys.targetStrainZ = 0; }, 125);

      const el = bezelFaceEls[faceIdx];
      if (el) { el.classList.add('lock-flash'); setTimeout(() => el.classList.remove('lock-flash'), 240); }

      const same = faceIdx === state.zenithFaceIdx && Math.round(state.totalSeconds / 60) === targetMin;
      showLockHint(same ? `LOCKED ${pad2(targetMin)}M · 双击重开` : `LOCKED · 双击切至 ${pad2(targetMin)}M`);
      return;
    }

    state.lastLockedBezelClick = null;
    engageGearMinutes(targetMin, faceIdx);
  }

  /* ==============================================================
     10. DUAL-MODE WHEEL ENGINE: NOTCHED MOUSE vs 1:1 FLUID TRACKPAD
     ============================================================== */
  function getActiveInputEngine() {
    return state.inputMode === 'auto' ? state.detectedInput : state.inputMode;
  }

  function getSignedWheelDelta(e) {
    // Unified direction across BOTH mouse wheel and trackpad (eliminates mid-scroll sign flips!):
    // standard: deltaY < 0 => + (up), deltaY > 0 => - (down); inverted flips both cleanly.
    let signed = -e.deltaY;
    if (state.wheelInvert === 'inverted') signed = -signed;
    return signed;
  }

  function updateScrollVelocity(absDelta, dtMs) {
    // Normalize approach speed into 0..1 (decays naturally after pauses)
    if (dtMs > 300) {
      state.scrollVelocity = 0.08;
      return;
    }
    const instSpeed = Math.min(1, (absDelta / Math.max(12, dtMs)) / 1.8);
    state.scrollVelocity = state.scrollVelocity * 0.62 + instSpeed * 0.38;
  }

  function computeAdaptiveDwellMs() {
    // Default 200ms (0.2s) at calm speed, smoothly extending up to 440ms when flicking fast!
    const extra = Math.round(Math.pow(Math.min(1, state.scrollVelocity), 1.15) * (MAX_DETENT_DWELL_MS - BASE_DETENT_DWELL_MS));
    return BASE_DETENT_DWELL_MS + extra;
  }

  function detectInputHardware(e, now) {
    const dt = now - state.lastWheelAt;
    state.lastWheelAt = now;
    const absY = Math.abs(e.deltaY);
    const absX = Math.abs(e.deltaX);
    updateScrollVelocity(absY, dt);
    const prev = state.detectedInput;

    if (e.deltaMode !== 0) {
      state.rapidStreamCount = 0;
      state.detectedInput = 'mouse';
    } else {
      const hasFraction = !Number.isInteger(e.deltaY);
      if (dt < 30 && (absY < 24 || hasFraction || absX > 0)) {
        state.rapidStreamCount = Math.min(8, state.rapidStreamCount + 1);
        if (state.rapidStreamCount >= 3 || hasFraction || absX > 1.5) {
          state.detectedInput = 'trackpad';
        }
      } else if (dt > 280 && absX === 0) {
        // Only fall back to discrete mouse after a genuine gesture pause (hysteresis)
        state.rapidStreamCount = 0;
        state.detectedInput = 'mouse';
      }
    }

    if (state.detectedInput !== prev) {
      // Resync fractional minute cleanly on engine handoff so no ±1 jump can occur
      state.fluidMinutes = Math.round(state.remainingSeconds / 60);
      phys.targetRatchetVisualAngle = 0;
    }
  }

  function cancelAutoEngage() {
    if (state.engageTimerId) { clearTimeout(state.engageTimerId); state.engageTimerId = null; }
    state.engageStartAt = 0;
    lockArc.classList.remove('sweeping');
    lockArc.style.strokeDashoffset = '433.54';
  }

  function scheduleAutoEngage() {
    cancelAutoEngage();
    // Wait ENGAGE_IDLE_WAIT_MS (0.5s) of zero scroll activity before showing & sweeping the lock arc
    state.engageStartAt = performance.now() + ENGAGE_IDLE_WAIT_MS;
    state.engageTimerId = setTimeout(() => {
      state.engageTimerId = null;
      state.engageStartAt = 0;
      lockArc.classList.remove('sweeping');
      lockArc.style.strokeDashoffset = '433.54';
      if (state.mode === 'adjusting') {
        const finalMin = Math.max(MIN_MIN, Math.min(MAX_MIN, Math.round(state.remainingSeconds / 60)));
        state.totalSeconds = finalMin * 60;
        state.remainingSeconds = finalMin * 60;
        state.fluidMinutes = finalMin;
        state.mode = 'running';
        state.lastTickAt = performance.now();
        clearScrollStrain();
        audio.playClutchLock();
        updateUI();
        saveState();
        if (state.undoSnapshot) showUndoPill(`${pad2(finalMin)}:00`);
      }
    }, ENGAGE_IDLE_WAIT_MS + ENGAGE_SWEEP_MS);
  }

  function enterAdjustingMode(snapshotIfActive = true) {
    if (state.mode === 'adjusting') return;
    if (snapshotIfActive && (state.mode === 'running' || state.mode === 'paused')) {
      state.undoSnapshot = {
        mode: state.mode,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        zenithFaceIdx: state.zenithFaceIdx,
      };
    } else {
      state.undoSnapshot = null;
    }
    const startMin = state.mode === 'idle'
      ? BEZEL_FACES[state.zenithFaceIdx]
      : Math.max(1, Math.round(state.remainingSeconds / 60));
    state.mode = 'adjusting';
    state.remainingSeconds = startMin * 60;
    state.totalSeconds = startMin * 60;
    state.fluidMinutes = startMin;
  }

  function computeHarmonicScaleIdx(minuteVal, dir) {
    const now = performance.now();
    // Reset single-scroll streak after 820ms idle pause
    if (now - state.lastStepCommitAt > 820) {
      state.scrollStreak = 0;
    } else {
      state.scrollStreak = Math.max(-3, Math.min(8, state.scrollStreak + dir));
    }
    state.lastStepCommitAt = now;

    // Subtle zone register shift [1, 2, 3, 4] so even 30–60m stays warm and NEVER climbs too high!
    let zoneBase = 2;
    if (minuteVal <= FIXED_KEY_GEARS[0]) zoneBase = 1;
    else if (minuteVal <= FIXED_KEY_GEARS[1]) zoneBase = 2;
    else if (minuteVal <= FIXED_KEY_GEARS[2]) zoneBase = 3;
    else zoneBase = 4;

    return Math.max(0, Math.min(12, zoneBase + state.scrollStreak));
  }

  function commitMinuteValue(nextMin, dir, subtleSound = false) {
    const clamped = Math.max(MIN_MIN, Math.min(MAX_MIN, nextMin));
    const prevMin = Math.round(state.remainingSeconds / 60);
    if (clamped === prevMin) {
      phys.targetStrainZ = dir * 3.5;
      setTimeout(() => { phys.targetStrainZ = 0; }, 100);
      audio.playLockedRecoil();
      return false;
    }

    state.remainingSeconds = clamped * 60;
    state.totalSeconds = clamped * 60;
    state.fluidMinutes = clamped;

    const detents = getAllDetentMinutes();
    const isDetent = detents.includes(clamped);
    const bezelIdx = BEZEL_FACES.indexOf(clamped);

    if (isDetent) {
      // Reaching a preset landmark resets local streak & engages velocity-adaptive detent dwell (base 0.2s)!
      const dwellMs = computeAdaptiveDwellMs();
      const now = performance.now();
      state.tpDwellUntil = now + dwellMs;
      state.mouseDwellUntil = now + dwellMs;
      state.tpDetentEscapeAccum = 0;
      state.scrollStreak = 0;
      state.lastStepCommitAt = now;
      if (bezelIdx !== -1) rotateBezelToZenith(bezelIdx, false);
      else phys.bounceVelY = state.motionVariant === 'tight-all' ? -0.8 : -1.8;
      audio.playDetentSnap(clamped);
      bumpDigits(true);
    } else {
      const scaleIdx = computeHarmonicScaleIdx(clamped, dir);
      audio.playToothTick(dir, subtleSound, scaleIdx);
      bumpDigits(false);
      phys.targetStrainZ = dir * (state.motionVariant === 'tight-all' ? 0.8 : 1.3);
      setTimeout(() => { phys.targetStrainZ = 0; }, 65);
    }

    updateUI();
    scheduleAutoEngage();
    return true;
  }

  /* ENGINE A: NOTCHED SCROLL-WHEEL MOUSE (1 physical notch = 1 exact tooth, notch-based detents!) */
  function handleMouseWheelNotch(e, now) {
    const signed = getSignedWheelDelta(e);
    const dir = Math.sign(signed);
    if (dir === 0) return;

    // Shift + Mouse Wheel: jump directly across preset detents!
    if (e.shiftKey) {
      enterAdjustingMode(true);
      const curMin = Math.round(state.remainingSeconds / 60);
      const detents = getAllDetentMinutes();
      let target;
      if (dir > 0) target = detents.find((m) => m > curMin) ?? detents[detents.length - 1];
      else target = [...detents].reverse().find((m) => m < curMin) ?? detents[0];
      commitMinuteValue(target, dir, false);
      return;
    }

    // Running (Locked) guard: 1st notch recoils, 2nd deliberate notch breaks lock!
    if (state.mode === 'running') {
      const prev = state.mouseLockResist;
      if (prev && prev.dir === dir && (now - prev.at) <= MOUSE_BREAKOUT_WINDOW_MS) {
        state.mouseLockResist = null;
        hideTension();
        enterAdjustingMode(true);
        audio.playKeyUp(false);
        updateUI();
        scheduleAutoEngage();
        return;
      }
      state.mouseLockResist = { dir, at: now };
      audio.playLockedRecoil();
      phys.targetStrainZ = dir * 5.2;
      showTension(0.5);
      showLockHint('LOCKED · 再拨一格破锁微调');
      setTimeout(() => { phys.targetStrainZ = 0; hideTension(); }, 180);
      return;
    }

    enterAdjustingMode(true);
    const curMin = Math.round(state.remainingSeconds / 60);
    const detents = getAllDetentMinutes();
    const onDetent = detents.includes(curMin);

    // Velocity-adaptive time-based detent hold (default 0.2s, longer on fast spin) + 1-notch escape feel!
    if (onDetent) {
      if (now < state.mouseDwellUntil) {
        // Still inside the 0.2s+ velocity catch window -> hold firmly on preset!
        audio.playStrainTick();
        phys.targetStrainZ = dir * 4.6;
        showTension(0.45);
        setTimeout(() => { phys.targetStrainZ = 0; }, 110);
        clearTimeout(state._mTensionTimer);
        state._mTensionTimer = setTimeout(hideTension, 260);
        scheduleAutoEngage();
        return;
      }
      const prev = state.mouseDetentResist;
      if (prev && prev.min === curMin && prev.dir === dir && (now - prev.at) <= MOUSE_BREAKOUT_WINDOW_MS) {
        state.mouseDetentResist = null;
        hideTension();
        commitMinuteValue(curMin + dir, dir, false);
        return;
      }
      state.mouseDetentResist = { min: curMin, dir, at: now };
      audio.playLockedRecoil();
      phys.targetStrainZ = dir * 5.2;
      showTension(0.6);
      setTimeout(() => { phys.targetStrainZ = 0; }, 120);
      clearTimeout(state._mTensionTimer);
      state._mTensionTimer = setTimeout(hideTension, 420);
      scheduleAutoEngage();
      return;
    }

    // Normal 1-notch = 1-tooth exact step!
    state.mouseDetentResist = null;
    commitMinuteValue(curMin + dir, dir, false);
  }

  /* ENGINE B: MAC TRACKPAD (1:1 Fluid Direct-Follow Dial + Magnetic Well Damping!) */
  function handleTrackpadFluid(e, now) {
    let signed = getSignedWheelDelta(e);
    signed = Math.max(-55, Math.min(55, signed));
    const dir = Math.sign(signed);
    if (dir === 0) return;

    // Filter out tiny opposite-sign micro-jitter on Mac trackpad finger lift-off
    if (state.lastWheelDir !== 0 && dir !== state.lastWheelDir && Math.abs(signed) < 2.4 && (now - state.lastWheelDirAt) < 120) {
      return;
    }
    if (Math.abs(signed) >= 2.4) {
      state.lastWheelDir = dir;
      state.lastWheelDirAt = now;
    }

    // Running (Locked) elastic spring-back under fingers!
    if (state.mode === 'running') {
      state.tpLockPushAccum += signed;
      const wakeThreshold = 68;
      const ratio = Math.min(1, Math.abs(state.tpLockPushAccum) / wakeThreshold);
      // 1:1 elastic deflection right under your fingers!
      phys.targetStrainZ = Math.sign(state.tpLockPushAccum) * ratio * 5.2;
      phys.targetRatchetVisualAngle = Math.sign(state.tpLockPushAccum) * ratio * 8;
      showTension(ratio);

      if (Math.abs(state.tpLockPushAccum) < wakeThreshold) {
        if (now - state.lastStrainSoundAt > 95) {
          audio.playStrainTick();
          state.lastStrainSoundAt = now;
        }
        clearTimeout(state._tpWakeReset);
        state._tpWakeReset = setTimeout(() => {
          state.tpLockPushAccum = 0;
          phys.targetStrainZ = 0;
          phys.targetRatchetVisualAngle = 0;
          hideTension();
        }, 220);
        return;
      }

      state.tpLockPushAccum = 0;
      phys.targetStrainZ = 0;
      hideTension();
      enterAdjustingMode(true);
      audio.playKeyUp(false);
      updateUI();
      scheduleAutoEngage();
      return;
    }

    enterAdjustingMode(true);
    const curInt = Math.round(state.remainingSeconds / 60);
    const detents = getAllDetentMinutes();
    const onDetent = detents.includes(curInt);

    // Inside velocity-adaptive magnetic detent dwell (default 0.2s, longer on fast flicks!)
    if (onDetent && now < state.tpDwellUntil) {
      const remRatio = Math.max(0.18, Math.min(0.85, 1 - (state.tpDwellUntil - now) / MAX_DETENT_DWELL_MS));
      phys.targetStrainZ = dir * 3.4;
      phys.targetRatchetVisualAngle = dir * 4;
      showTension(remRatio);
      audio.playStrainTick();
      scheduleAutoEngage();
      // Always snap back upright & hide tension bar if fingers stop during dwell!
      clearTimeout(state._tpDetentDecay);
      state._tpDetentDecay = setTimeout(() => {
        phys.targetStrainZ = 0;
        phys.targetRatchetVisualAngle = 0;
        hideTension();
      }, 200);
      return;
    }

    if (onDetent) {
      // After the 0.2s+ dwell finishes, light crisp escape threshold frees you smoothly!
      const escapeThreshold = 58;
      state.tpDetentEscapeAccum += signed;
      const ratio = Math.min(1, Math.abs(state.tpDetentEscapeAccum) / escapeThreshold);
      phys.targetStrainZ = Math.sign(state.tpDetentEscapeAccum) * ratio * 5.2;
      phys.targetRatchetVisualAngle = Math.sign(state.tpDetentEscapeAccum) * ratio * 5.0;
      showTension(ratio);

      if (ratio > 0.25) audio.playStrainTick();

      if (Math.abs(state.tpDetentEscapeAccum) >= escapeThreshold) {
        const escDir = Math.sign(state.tpDetentEscapeAccum);
        state.tpDetentEscapeAccum = 0;
        phys.targetStrainZ = 0;
        hideTension();
        commitMinuteValue(curInt + escDir, escDir, true);
      } else {
        scheduleAutoEngage();
      }

      clearTimeout(state._tpDetentDecay);
      state._tpDetentDecay = setTimeout(() => {
        phys.targetStrainZ = 0;
        phys.targetRatchetVisualAngle = 0;
        hideTension();
        state.tpDetentEscapeAccum *= 0.25;
      }, 210);
      return;
    }

    // Smooth 1:1 continuous direct-following between detents!
    hideTension();
    const pxPerMinute = 32;
    const prevInt = Math.round(state.fluidMinutes);
    state.fluidMinutes = Math.max(MIN_MIN, Math.min(MAX_MIN, state.fluidMinutes + signed / pxPerMinute));
    const nextInt = Math.round(state.fluidMinutes);

    // 1:1 visual micro-rotation of the 60-tooth scale following sub-minute finger travel!
    const fracOffset = state.fluidMinutes - nextInt; // -0.5 .. +0.5
    phys.targetRatchetVisualAngle = fracOffset * 6;  // 6deg per tooth

    if (nextInt !== prevInt) {
      const stepDir = Math.sign(nextInt - prevInt);
      const target = prevInt + stepDir;
      state.fluidMinutes = target;
      if (detents.includes(target)) {
        phys.targetRatchetVisualAngle = 0;
      }
      commitMinuteValue(target, stepDir, true);
    } else {
      scheduleAutoEngage();
    }
  }

  function handleWidgetWheel(e) {
    e.preventDefault();
    audio.ensure();
    showAudioUnlockPillIfNeeded();
    hideLockHint();
    if (Math.abs(e.deltaY) < 0.4) return;

    const now = performance.now();
    detectInputHardware(e, now);
    const engine = getActiveInputEngine();

    if (engine === 'mouse') handleMouseWheelNotch(e, now);
    else handleTrackpadFluid(e, now);

    // Refresh telemetry pill without heavy re-render
    const tag = state.inputMode === 'auto' ? 'AUTO' : 'LOCK';
    deviceText.textContent = `${tag}: ${engine === 'mouse' ? 'MOUSE' : 'TRACKPAD'}`;
  }

  /* ==============================================================
     11. CENTRAL PUSH-CLUTCH (Physical Downstroke -> Upstroke Rebound!)
     ============================================================== */
  function pressClutchDown() {
    widgetAnchor.classList.add('clutch-pressed');
    phys.targetPressDepth = 1;
    audio.playKeyDown(true);
  }

  function releaseClutchAndToggle() {
    widgetAnchor.classList.remove('clutch-pressed');
    phys.targetPressDepth = 0;
    clearScrollStrain();

    dismissUndoPill();
    hideLockHint();

    if (state.mode === 'done') {
      state.mode = 'idle';
      state.remainingSeconds = BEZEL_FACES[state.zenithFaceIdx] * 60;
      state.totalSeconds = state.remainingSeconds;
      audio.playPlungerPop();
      phys.bounceVelY = -1.8;
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'adjusting') {
      cancelAutoEngage();
      const finalMin = Math.max(MIN_MIN, Math.min(MAX_MIN, Math.round(state.remainingSeconds / 60)));
      state.totalSeconds = finalMin * 60;
      state.remainingSeconds = finalMin * 60;
      state.mode = 'running';
      state.lastTickAt = performance.now();
      audio.playPlungerPop();
      phys.bounceVelY = -1.6;
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'idle') {
      const zMin = BEZEL_FACES[state.zenithFaceIdx];
      state.totalSeconds = zMin * 60;
      state.remainingSeconds = zMin * 60;
      state.fluidMinutes = zMin;
      state.mode = 'running';
      state.lastTickAt = performance.now();
      audio.playPlungerPop();
      phys.bounceVelY = -1.8;
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'running') {
      // PLUNGE TOP MECHANICAL PIN DOWNWARD INTO HOUSING TO PAUSE!
      state.mode = 'paused';
      audio.playPlungerInsert();
      phys.bounceVelY = 2.6; // Crisp downward bolt-seating impulse!
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'paused') {
      // POP TOP MECHANICAL PIN UPWARD TO RESUME!
      state.mode = 'running';
      state.lastTickAt = performance.now();
      audio.playPlungerPop();
      phys.bounceVelY = -2.2;
      updateUI(); saveState();
    }
  }

  /* ==============================================================
     12. POINTER INTERACTION (DRAG / BEZEL CLICK / PUSH-CLUTCH DIAL)
     ============================================================== */
  let dragState = null;

  widgetMotion.addEventListener('pointerdown', (e) => {
    if (e.button !== 0) return;
    audio.ensure();
    hideAudioUnlockPill();
    widgetMotion.focus({ preventScroll: true });
    updateMechKeysVisibility();

    const bezelEl = e.target.closest('.bezel-face');
    const dialEl = e.target.closest('#dialRecess');
    const plungerEl = e.target.closest('#plungerBtn');

    dragState = {
      pointerId: e.pointerId,
      startX: e.clientX, startY: e.clientY,
      originX: state.posX, originY: state.posY,
      lastX: e.clientX,
      moved: false,
      bezelFaceIdx: bezelEl ? Number(bezelEl.dataset.edge) : -1,
      hitDial: Boolean(dialEl || plungerEl),
    };

    if (dragState.hitDial) {
      pressClutchDown();
    }
    widgetMotion.setPointerCapture(e.pointerId);
  });

  widgetMotion.addEventListener('pointermove', (e) => {
    if (dragState && dragState.pointerId === e.pointerId) {
      const dx = e.clientX - dragState.startX;
      const dy = e.clientY - dragState.startY;
      if (!dragState.moved && Math.hypot(dx, dy) > 6) {
        dragState.moved = true;
        // Cancel clutch press if user started dragging the widget!
        if (dragState.hitDial) {
          widgetAnchor.classList.remove('clutch-pressed');
          phys.targetPressDepth = 0;
        }
        widgetAnchor.classList.add('dragging');
        phys.targetDragLift = 1;
      }
      if (dragState.moved) {
        const vx = e.clientX - dragState.lastX;
        dragState.lastX = e.clientX;
        state.posX = clampPosX(dragState.originX + dx);
        state.posY = clampPosY(dragState.originY + dy);
        phys.targetDragSwayZ = Math.max(-11, Math.min(11, vx * 0.48));
      }
      return;
    }

    // Subtle cursor-proximity tilt
    const rect = cubeShell.getBoundingClientRect();
    if (rect.width > 0) {
      const nx = (e.clientX - rect.left) / rect.width;
      const ny = (e.clientY - rect.top) / rect.height;
      phys.targetHoverY = (nx - 0.5) * 6.5;
      phys.targetHoverX = (0.5 - ny) * 6.5;
    }
  });

  function endPointer(e) {
    if (!dragState || dragState.pointerId !== e.pointerId) return;
    const { moved, bezelFaceIdx, hitDial } = dragState;
    dragState = null;

    if (widgetMotion.hasPointerCapture(e.pointerId)) {
      widgetMotion.releasePointerCapture(e.pointerId);
    }

    if (moved) {
      widgetAnchor.classList.remove('dragging');
      phys.targetDragLift = 0;
      phys.targetDragSwayZ = 0;
      phys.bounceVelY = 3.0;
      audio.playDeskSettle();
      saveState();
      return;
    }

    if (bezelFaceIdx >= 0) {
      handleBezelClick(bezelFaceIdx);
    } else if (hitDial) {
      releaseClutchAndToggle();
    }
  }

  widgetMotion.addEventListener('pointerup', endPointer);
  widgetMotion.addEventListener('pointercancel', endPointer);
  widgetMotion.addEventListener('pointerleave', () => { phys.targetHoverX = 0; phys.targetHoverY = 0; });
  widgetMotion.addEventListener('wheel', handleWidgetWheel, { passive: false });
  widgetMotion.addEventListener('focus', updateMechKeysVisibility);
  widgetMotion.addEventListener('blur', updateMechKeysVisibility);

  // Clicking physical keycaps on screen also does Downstroke -> Upstroke!
  mechKeysRack.addEventListener('pointerdown', (e) => {
    e.preventDefault();
    const cap = e.target.closest('.mech-keycap');
    if (!cap) return;
    audio.ensure();
    cap.classList.add('pressed');
    audio.playKeyDown(false);
    const idx = Number(cap.dataset.keyIdx);
    const min = FIXED_KEY_GEARS[idx];
    if (typeof min === 'number') engageGearMinutes(min);
  });
  mechKeysRack.addEventListener('pointerup', (e) => {
    keycapEls.forEach((c) => {
      if (c.classList.contains('pressed')) {
        c.classList.remove('pressed');
        audio.playKeyUp(false);
      }
    });
    widgetMotion.focus({ preventScroll: true });
  });
  mechKeysRack.addEventListener('pointerleave', () => {
    keycapEls.forEach((c) => c.classList.remove('pressed'));
  });

  /* ==============================================================
     13. KEYBOARD PHYSICAL TWO-STAGE LINKAGE (DOWNSTROKE + UPSTROKE!)
     ============================================================== */
  function parseKeyGearNum(e) {
    const m = /^(Digit|Numpad)([1-4])$/.exec(e.code);
    if (m) return Number(m[2]);
    if (/^[1-4]$/.test(e.key)) return Number(e.key);
    return 0;
  }

  window.addEventListener('keydown', (e) => {
    if (e.target && ['INPUT', 'TEXTAREA'].includes(e.target.tagName)) return;
    audio.ensure();
    hideAudioUnlockPill();

    const focused = document.activeElement === widgetMotion;

    // Focused 1–4 Physical Keycap Downstroke (1:1 synced with the 4 bezel presets!)
    if (focused && !e.metaKey && !e.ctrlKey && !e.altKey) {
      const num = parseKeyGearNum(e);
      if (num >= 1 && num <= 4) {
        e.preventDefault();
        if (e.repeat || state.heldKeys.has(`gear-${num}`)) return;
        state.heldKeys.add(`gear-${num}`);

        const cap = keycapEls[num - 1];
        if (cap) cap.classList.add('pressed');
        audio.playKeyDown(false);

        const targetMin = FIXED_KEY_GEARS[num - 1];
        const curMin = Math.round(state.totalSeconds / 60);
        if (state.mode === 'running' && curMin === targetMin) {
          phys.bounceVelY = -2.4;
          bumpDigits(true);
        } else {
          engageGearMinutes(targetMin);
        }
        return;
      }
    }

    // Space = Central Push-Clutch Downstroke (press & hold depresses body, keyup springs & toggles!)
    if (e.code === 'Space') {
      e.preventDefault();
      if (e.repeat || state.heldKeys.has('Space')) return;
      state.heldKeys.add('Space');
      pressClutchDown();
      return;
    }

    if (e.key === 'ArrowUp' || e.key === 'ArrowRight') {
      e.preventDefault();
      enterAdjustingMode(true);
      const curMin = Math.round(state.remainingSeconds / 60);
      commitMinuteValue(curMin + 1, 1, false);
    } else if (e.key === 'ArrowDown' || e.key === 'ArrowLeft') {
      e.preventDefault();
      enterAdjustingMode(true);
      const curMin = Math.round(state.remainingSeconds / 60);
      commitMinuteValue(curMin - 1, -1, false);
    } else if (e.key === 'Escape') {
      if (state.undoSnapshot) performUndo();
      else if (state.mode === 'done' || state.mode === 'paused') {
        state.mode = 'idle';
        audio.playKeyUp(true);
        updateUI(); saveState();
      } else if (labDrawer.classList.contains('open')) {
        toggleLab(false);
      }
    } else if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z') {
      if (state.undoSnapshot) { e.preventDefault(); performUndo(); }
    }
  });

  window.addEventListener('keyup', (e) => {
    // Space Upstroke -> Spring rebound & toggle clutch!
    if (e.code === 'Space' && state.heldKeys.has('Space')) {
      state.heldKeys.delete('Space');
      releaseClutchAndToggle();
      return;
    }

    // 1–4 Keycap Upstroke -> Spring back up + light mechanical clack!
    const num = parseKeyGearNum(e);
    if (num >= 1 && num <= 4 && state.heldKeys.has(`gear-${num}`)) {
      state.heldKeys.delete(`gear-${num}`);
      const cap = keycapEls[num - 1];
      if (cap) cap.classList.remove('pressed');
      audio.playKeyUp(false);
    }
  });

  window.addEventListener('blur', () => {
    // Clean release if window loses focus while holding key
    state.heldKeys.clear();
    keycapEls.forEach((c) => c.classList.remove('pressed'));
    widgetAnchor.classList.remove('clutch-pressed');
    phys.targetPressDepth = 0;
  });

  /* ==============================================================
     14. 60FPS PHYSICS & TIMER LOOP
     ============================================================== */
  let lastFrame = performance.now();
  let lastDispSec = -1;
  let lastWallSec = -1;

  function loop(now) {
    const dt = Math.min(0.05, (now - lastFrame) / 1000);
    lastFrame = now;

    const wallSec = Math.floor(Date.now() / 1000);
    if (wallSec !== lastWallSec) {
      lastWallSec = wallSec;
      if (state.mode === 'idle' || wallSec % 15 === 0) updateUI();
    }

    if (state.mode === 'running') {
      if (state.lastTickAt === null) state.lastTickAt = now;
      const dSec = (now - state.lastTickAt) / 1000;
      state.lastTickAt = now;
      state.remainingSeconds = Math.max(0, state.remainingSeconds - dSec);

      const whole = Math.ceil(state.remainingSeconds);
      if (whole !== lastDispSec) {
        lastDispSec = whole;
        updateUI();
        if (whole % 5 === 0) saveState();
      }

      if (state.remainingSeconds <= 0) {
        state.remainingSeconds = 0;
        state.mode = 'done';
        audio.playComplete();
        phys.bounceVelY = -5.0;
        updateUI(); saveState();
      }
    } else {
      state.lastTickAt = null;
    }

    if (state.mode === 'adjusting' && state.engageStartAt > 0) {
      if (now >= state.engageStartAt) {
        lockArc.classList.add('sweeping');
        const p = Math.min(1, (now - state.engageStartAt) / ENGAGE_SWEEP_MS);
        lockArc.style.strokeDashoffset = (433.54 * (1 - p)).toFixed(1);
      } else {
        lockArc.classList.remove('sweeping');
        lockArc.style.strokeDashoffset = '433.54';
      }
    }

    // Smooth mechanical springs
    const lerp = (a, b, f) => a + (b - a) * Math.min(1, f * dt * 60);
    phys.hoverX = lerp(phys.hoverX, phys.targetHoverX, 0.14);
    phys.hoverY = lerp(phys.hoverY, phys.targetHoverY, 0.14);
    phys.dragSwayZ = lerp(phys.dragSwayZ, phys.targetDragSwayZ, 0.16);
    phys.dragLift = lerp(phys.dragLift, phys.targetDragLift, 0.18);
    phys.strainZ = lerp(phys.strainZ, phys.targetStrainZ, 0.28);
    phys.pauseTiltX = lerp(phys.pauseTiltX, phys.targetPauseTiltX, 0.16);
    phys.pressDepth = lerp(phys.pressDepth, phys.targetPressDepth, 0.38);
    phys.ratchetVisualAngle = lerp(phys.ratchetVisualAngle, phys.targetRatchetVisualAngle, 0.28);

    if (dragState && dragState.moved) {
      phys.targetDragSwayZ = lerp(phys.targetDragSwayZ, 0, 0.18);
    }

    // TWO COMPAREABLE MECHANICAL MOTION VARIANTS (A: Tight All | B: Steady Text)
    if (state.motionVariant === 'tight-all') {
      // VERSION A: Critically-damped surgical snap — ZERO wobble, instant keyboard response!
      const k = 920;
      const rForce = (phys.targetShellRollZ - phys.shellRollZ) * k;
      phys.shellVelZ = (phys.shellVelZ + rForce * dt) * Math.exp(-58 * dt);
      phys.shellRollZ += phys.shellVelZ * dt;
      if (Math.abs(phys.targetShellRollZ - phys.shellRollZ) < 0.08 && Math.abs(phys.shellVelZ) < 0.4) {
        phys.shellRollZ = phys.targetShellRollZ;
        phys.shellVelZ = 0;
      }
      // Center dial strictly counter-locked upright (0° wobble!)
      phys.screenCounterZ = -phys.shellRollZ;
      phys.screenVelZ = 0;
    } else {
      // VERSION B: Tactile weighted metallic outer roll, rock-steady center text (0° text wobble!)
      const k = 360;
      const rForce = (phys.targetShellRollZ - phys.shellRollZ) * k;
      phys.shellVelZ = (phys.shellVelZ + rForce * dt) * Math.exp(-22 * dt);
      phys.shellRollZ += phys.shellVelZ * dt;
      if (Math.abs(phys.targetShellRollZ - phys.shellRollZ) < 0.08 && Math.abs(phys.shellVelZ) < 0.4) {
        phys.shellRollZ = phys.targetShellRollZ;
        phys.shellVelZ = 0;
      }
      // Keep center dial & digits 100% dead-steady upright while outer block swings!
      phys.screenCounterZ = -phys.shellRollZ;
      phys.screenVelZ = 0;
    }

    // Tight mechanical vertical impulse (crisp settle, zero jelly bounce)
    const bForce = (0 - phys.bounceY) * 460;
    phys.bounceVelY = (phys.bounceVelY + bForce * dt) * Math.exp(-36 * dt);
    phys.bounceY += phys.bounceVelY * dt;

    // Apply GPU transforms (NO lying-down pause tilt — flat razor-sharp instrument plane!)
    widgetAnchor.style.transform =
      `translate3d(calc(-50% + ${state.posX.toFixed(1)}px), calc(-50% + ${(state.posY + phys.bounceY).toFixed(1)}px), 0)`;

    const rx = phys.hoverX * (1 - phys.dragLift * 0.8);
    const ry = phys.hoverY * (1 - phys.dragLift * 0.8);
    const rz = phys.dragSwayZ + phys.strainZ;
    const scale = 1 + phys.dragLift * 0.04 - phys.pressDepth * 0.036;
    const ty = -phys.dragLift * 9 + phys.pressDepth * 3.5;

    widgetMotion.style.transform =
      `translateY(${ty.toFixed(2)}px) scale(${scale.toFixed(4)}) rotateX(${rx.toFixed(2)}deg) rotateY(${ry.toFixed(2)}deg) rotateZ(${rz.toFixed(2)}deg)`;

    cubeShellWrapper.style.transform = `rotateZ(${phys.shellRollZ.toFixed(2)}deg)`;
    dialScreen.style.transform = `rotateZ(${phys.screenCounterZ.toFixed(2)}deg)`;
    ratchetRingGroup.style.transform = `rotate(${phys.ratchetVisualAngle.toFixed(2)}deg)`;

    const upright = `rotateZ(${(-phys.shellRollZ).toFixed(2)}deg)`;
    for (let i = 0; i < bezelLabelEls.length; i++) bezelLabelEls[i].style.transform = upright;

    requestAnimationFrame(loop);
  }

  /* ==============================================================
     15. LAB & THEME WIRING
     ============================================================== */
  function toggleLab(force) {
    const next = typeof force === 'boolean' ? force : !labDrawer.classList.contains('open');
    labDrawer.classList.toggle('open', next);
    labToggleBtn.setAttribute('aria-expanded', String(next));
  }

  themeRibbon.addEventListener('click', (e) => {
    const tab = e.target.closest('.theme-tab');
    if (!tab) return;
    audio.ensure();
    audio.playKeyDown(false);
    setTimeout(() => audio.playKeyUp(false), 55);
    state.theme = tab.dataset.theme;
    updateUI(); saveState();
  });

  variantRibbon.addEventListener('click', (e) => {
    const tab = e.target.closest('.theme-tab');
    if (!tab) return;
    audio.ensure();
    audio.playKeyDown(false);
    setTimeout(() => audio.playKeyUp(false), 50);
    state.motionVariant = tab.dataset.variant;
    updateUI(); saveState();
  });

  function auditionScrollSound() {
    if (state.soundMuted) return;
    audio.ensure();
    // 4-step preview so you immediately hear whether the gentle scale curve is ON or steady!
    [0, 95, 190, 285].forEach((ms, i) => {
      setTimeout(() => audio.playToothTick(1, false, 3 + i), ms);
    });
  }

  soundModeBtn.addEventListener('click', () => {
    state.soundMuted = !state.soundMuted;
    audio.muted = state.soundMuted;
    if (!state.soundMuted) {
      audio.ensure();
      setTimeout(() => audio.playToothTick(1, false, 5), 15);
    } else {
      hideAudioUnlockPill();
    }
    updateUI(); saveState();
  });

  labToggleBtn.addEventListener('click', (e) => {
    e.stopPropagation();
    audio.ensure();
    toggleLab();
  });

  document.addEventListener('pointerdown', (e) => {
    audio.ensure();
    hideAudioUnlockPill();
    if (labDrawer.classList.contains('open') && !labDrawer.contains(e.target) && !labToggleBtn.contains(e.target)) {
      toggleLab(false);
    }
  });

  document.querySelectorAll('.seg-group').forEach((g) => {
    const k = g.dataset.control;
    g.addEventListener('click', (e) => {
      const b = e.target.closest('.seg-btn');
      if (!b) return;
      audio.ensure();
      state[k] = b.dataset.val;
      if (k === 'scrollSound' || k === 'scrollScale') {
        audio.scrollSound = state.scrollSound;
        audio.scrollScale = state.scrollScale;
        auditionScrollSound();
      } else if (k === 'presetSound') {
        audio.presetSound = state.presetSound;
        audio.playDetentSnap(30);
      } else if (k === 'alarmSound') {
        audio.alarmSound = state.alarmSound;
        audio.playComplete();
      } else {
        audio.playToothTick(1, false, 5);
      }
      updateUI(); saveState();
    });
  });

  // Custom 4-side Preset Editor (live-syncs bezel labels, keys 1–4, & scroll detents!)
  presetInputs.forEach((inp) => {
    const commitInput = () => {
      const faceIdx = Number(inp.dataset.face);
      let val = parseInt(inp.value, 10);
      if (Number.isNaN(val)) val = BEZEL_FACES[faceIdx];
      val = Math.max(MIN_MIN, Math.min(MAX_MIN, val));
      BEZEL_FACES[faceIdx] = val;
      inp.value = String(val);
      syncPresetsToDOM();
      if (state.mode === 'idle' && faceIdx === state.zenithFaceIdx) {
        state.totalSeconds = val * 60;
        state.remainingSeconds = val * 60;
        state.fluidMinutes = val;
      }
      audio.ensure();
      audio.playDetentSnap(val);
      updateUI(); saveState();
    };
    inp.addEventListener('change', commitInput);
    inp.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') { e.preventDefault(); commitInput(); inp.blur(); }
    });
  });

  resetPresetsBtn.addEventListener('click', () => {
    BEZEL_FACES = [...DEFAULT_BEZEL_FACES];
    syncPresetsToDOM();
    if (state.mode === 'idle') {
      const zMin = BEZEL_FACES[state.zenithFaceIdx];
      state.totalSeconds = zMin * 60;
      state.remainingSeconds = zMin * 60;
      state.fluidMinutes = zMin;
    }
    audio.ensure();
    audio.playDetentSnap(30);
    updateUI(); saveState();
  });

  testFinishBtn.addEventListener('click', () => {
    audio.ensure();
    cancelAutoEngage(); dismissUndoPill(); hideLockHint();
    state.totalSeconds = 5 * 60;
    state.remainingSeconds = 4;
    state.mode = 'running';
    state.lastTickAt = performance.now();
    rotateBezelToZenith(2, false);
    audio.playToothTick(1);
    updateUI(); toggleLab(false);
  });

  toNeutralBtn.addEventListener('click', () => {
    audio.ensure();
    cancelAutoEngage(); dismissUndoPill(); hideLockHint();
    state.mode = 'idle';
    audio.playKeyUp(true);
    updateUI(); saveState(); toggleLab(false);
  });

  centerWidgetBtn.addEventListener('click', () => {
    audio.ensure();
    state.posX = 0; state.posY = 0;
    phys.bounceVelY = -3.8;
    audio.playDeskSettle();
    saveState();
  });

  undoBtn.addEventListener('click', performUndo);
  break5Btn.addEventListener('click', () => engageGearMinutes(5, 2));
  dismissDoneBtn.addEventListener('click', () => {
    audio.ensure();
    state.mode = 'idle';
    state.remainingSeconds = BEZEL_FACES[state.zenithFaceIdx] * 60;
    state.totalSeconds = state.remainingSeconds;
    audio.playKeyUp(true);
    updateUI(); saveState();
  });
  guideCloseBtn.addEventListener('click', () => guideCard.classList.add('hidden'));

  window.addEventListener('resize', () => {
    state.posX = clampPosX(state.posX);
    state.posY = clampPosY(state.posY);
  });

  /* ==============================================================
     16. BOOTSTRAP
     ============================================================== */
  loadState();
  updateUI();
  requestAnimationFrame(loop);
})();
