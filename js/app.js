(() => {
  'use strict';

  /* ==============================================================
     1. CONFIGURATION
     ============================================================== */
  const DEFAULT_BEZEL_FACES = [30, 60, 5, 15];
  // Dynamic 4 symmetric bezel edges: [Top=0, Right=1, Bottom=2, Left=3] (0 represents ∞ Stopwatch!)
  let BEZEL_FACES = [...DEFAULT_BEZEL_FACES];
  // Sorted ascending for keyboard 1–4 muscle memory; 0 (∞ Stopwatch) ALWAYS sorts largest (last)!
  function sortPresetGears(arr) {
    return [...arr].sort((a, b) => (a === 0 ? 999 : a) - (b === 0 ? 999 : b));
  }
  let FIXED_KEY_GEARS = sortPresetGears(BEZEL_FACES);

  const MAX_MIN = 60;
  const MIN_MIN = 1;
  const STOPWATCH_SLOT = MAX_MIN + 1; // 61 = ∞ Stopwatch always sits cleanly above 60!
  const ENGAGE_IDLE_WAIT_MS = 500;
  const ENGAGE_SWEEP_MS = 720;
  const BASE_DETENT_DWELL_MS = 200;
  const MAX_DETENT_DWELL_MS = 440;
  const DBL_CLICK_MS = 480;
  const DIAL_DBL_CLICK_MS = 400;
  const MOUSE_BREAKOUT_WINDOW_MS = 720;
  const STORAGE_KEY = 'linkage_mech_proto_v4';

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
    mode: 'idle',           // 'idle' | 'adjusting' | 'running' | 'paused' | 'done'
    isStopwatch: false,
    totalSeconds: 30 * 60,
    remainingSeconds: 30 * 60,
    elapsedSeconds: 0,
    fluidMinutes: 30,       // Continuous fractional minute (1..60, 61 = ∞ Stopwatch)
    zenithFaceIdx: 0,       // 0:30, 1:60, 2:05, 3:15
    lastTickAt: null,

    // Preferences
    theme: 'te-obsidian',
    wallpaper: 'obsidian-grid',
    size: 'md',
    motionVariant: 'tight-all',      // 'tight-all' (Version A) | 'steady-text' (Version B)
    scrollSound: 'mahjong',          // Channel 1
    scrollScale: 'on',               // Optional gentle scale curve: 'on' | 'off'
    presetSound: 'fortnite-hit',     // Channel 2
    alarmSound: 'warm-bell',         // Channel 3
    soundMuted: false,
    inputMode: 'auto',               // 'auto' | 'mouse' | 'trackpad'
    detectedInput: 'mouse',
    wheelInvert: 'standard',         // 'standard' | 'inverted'
    idleDisplay: 'clock',            // 'clock' | 'timer'

    // Scroll streak for gentle pitch progression
    scrollStreak: 0,
    lastStepCommitAt: 0,

    // Desktop position
    posX: 0,
    posY: 0,

    // Wheel / Trackpad detector, velocity tracker & detent dwell state
    lastWheelAt: 0,
    lastWheelDir: 0,
    lastWheelDirAt: 0,
    scrollVelocity: 0,
    rapidStreamCount: 0,
    mouseDwellUntil: 0,
    mouseDetentResist: null,
    mouseLockResist: null,
    tpDetentEscapeAccum: 0,
    tpLockPushAccum: 0,
    tpScrollAudioAccum: 0,
    tpDwellUntil: 0,
    tpDwellDuration: 0,
    tpDwellBaseRatio: 0,
    tpBypassDetentSlot: null,

    // Auto-engage timer
    engageStartAt: 0,
    engageTimerId: null,

    // Double-click protection & dial double-click -> Clock
    lastLockedBezelClick: null,
    lastDialClickAt: 0,
    preDialClickSnapshot: null,

    // Undo recovery (4.4s Esc / Cmd+Z)
    undoSnapshot: null,
    undoHideTimer: null,

    // Physical pressed keys tracking
    heldKeys: new Set(),
  };

  const phys = {
    dragSwayZ: 0, targetDragSwayZ: 0, dragLift: 0, targetDragLift: 0,
    strainZ: 0, targetStrainZ: 0,
    pressDepth: 0, targetPressDepth: 0,

    shellRollZ: 0, targetShellRollZ: 0, shellVelZ: 0,
    screenCounterZ: 0,

    ratchetVisualAngle: 0,
    targetRatchetVisualAngle: 0,

    bounceY: 0, bounceVelY: 0,
  };

  // Positive countdown detents strictly match explicit bezel presets (> 0); ∞ (61) is always a detent too!
  function getAllDetentMinutes() {
    return Array.from(new Set(BEZEL_FACES.filter((m) => m > 0))).sort((a, b) => a - b);
  }

  /* ==============================================================
     6. PERSISTENCE
     ============================================================== */
  function clampPosX(x) { const h = window.innerWidth / 2 - 130; return Math.max(-h, Math.min(h, x)); }
  function clampPosY(y) { const h = window.innerHeight / 2 - 140; return Math.max(-h + 22, Math.min(h - 20, y)); }

  function syncPresetsToDOM() {
    FIXED_KEY_GEARS = sortPresetGears(BEZEL_FACES);
    bezelFaceEls.forEach((el, idx) => {
      const val = BEZEL_FACES[idx];
      const isInf = val === 0;
      el.dataset.min = String(val);
      el.setAttribute('aria-label', isInf ? '∞ 正向计时' : `${val} 分钟档`);
      bezelLabelEls[idx].textContent = isInf ? '∞' : pad2(val);
      bezelLabelEls[idx].classList.toggle('is-infinity', isInf);
    });
    presetInputs.forEach((inp, idx) => {
      if (document.activeElement !== inp) {
        inp.value = BEZEL_FACES[idx] === 0 ? '∞' : String(BEZEL_FACES[idx]);
      }
    });
  }

  function saveState() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify({
        mode: state.mode === 'adjusting' ? 'running' : state.mode,
        isStopwatch: state.isStopwatch,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        elapsedSeconds: state.elapsedSeconds,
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
        if (Array.isArray(p.presets) && p.presets.length === 4 && p.presets.every((n) => typeof n === 'number' && n >= 0 && n <= 60)) {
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
        state.isStopwatch = Boolean(p.isStopwatch);
        if (typeof p.totalSeconds === 'number' && p.totalSeconds >= 60) {
          state.totalSeconds = Math.min(MAX_MIN * 60, p.totalSeconds);
        }
        let rem = typeof p.remainingSeconds === 'number' ? p.remainingSeconds : state.totalSeconds;
        let elap = typeof p.elapsedSeconds === 'number' ? p.elapsedSeconds : 0;
        if (p.mode === 'running' && typeof p.savedAt === 'number') {
          const dSec = Math.max(0, (Date.now() - p.savedAt) / 1000);
          if (state.isStopwatch) elap += dSec;
          else rem = Math.max(0, rem - dSec);
        }
        state.remainingSeconds = rem;
        state.elapsedSeconds = elap;
        state.fluidMinutes = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, rem / 60);
        if (p.mode === 'running') state.mode = (state.isStopwatch || rem > 0) ? 'running' : 'done';
        else if (p.mode === 'paused' && (state.isStopwatch || rem > 0)) state.mode = 'paused';
        else if (p.mode === 'done') state.mode = 'done';
        else {
          state.mode = 'idle';
          const zMin = BEZEL_FACES[state.zenithFaceIdx];
          state.isStopwatch = zMin === 0;
          if (zMin > 0) {
            state.totalSeconds = zMin * 60;
            state.remainingSeconds = state.totalSeconds;
          } else {
            state.elapsedSeconds = 0;
          }
        }
      }
      // Optional query params for preview/showcase captures
      const q = new URLSearchParams(window.location.search);
      const v = (q.get('variant') || '').toLowerCase();
      if (v === 'a' || v === 'tight-all') state.motionVariant = 'tight-all';
      else if (v === 'b' || v === 'steady-text') state.motionVariant = 'steady-text';
      const qt = q.get('theme');
      if (['te-obsidian', 'noir-gold', 'walnut-wood', 'braun-66', 'osc-phosphor', 'mono-00'].includes(qt)) state.theme = qt;
      const qw = q.get('wallpaper');
      if (['obsidian-grid', 'sequoia-dark', 'studio-light'].includes(qw)) state.wallpaper = qw;
      const qs = q.get('size');
      if (['sm', 'md', 'lg'].includes(qs)) state.size = qs;
      if (q.get('clean') === '1') stage.classList.add('clean-showcase');
      const qm = q.get('mode');
      if (qm === 'running') {
        state.isStopwatch = false;
        state.totalSeconds = 25 * 60;
        state.remainingSeconds = 14 * 60 + 52;
        state.mode = 'running';
        BEZEL_FACES[0] = 25;
      } else if (qm === 'paused') {
        state.isStopwatch = false;
        state.totalSeconds = 25 * 60;
        state.remainingSeconds = 25 * 60;
        state.mode = 'paused';
        BEZEL_FACES[0] = 25;
      } else if (qm === 'stopwatch') {
        state.isStopwatch = true;
        state.elapsedSeconds = 12 * 60 + 38;
        state.mode = 'running';
        BEZEL_FACES[1] = 0;
        state.zenithFaceIdx = 1;
        phys.targetShellRollZ = phys.shellRollZ = -90;
        phys.screenCounterZ = 90;
      } else if (qm === 'clock') {
        state.mode = 'idle';
        state.idleDisplay = 'clock';
      }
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
  function fmtStopwatch(sec) {
    const s = Math.max(0, Math.floor(sec));
    if (s >= 3600) {
      return `${pad2(Math.floor(s / 3600))}:${pad2(Math.floor((s % 3600) / 60))}`;
    }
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

  function renderDialPair(left, right, breathe = false) {
    const cls = breathe ? 'dial-colon colon-breathe' : 'dial-colon';
    dialTime.innerHTML = `<span>${left}</span><span class="${cls}"><i></i><i></i></span><span>${right}</span>`;
  }

  function updateUI() {
    const wc = getWallClock();
    const clockStr = `${wc.hh}:${wc.mm}`;
    menubarClock.textContent = clockStr;

    const curMin = state.mode === 'adjusting'
      ? Math.round(state.remainingSeconds / 60)
      : Math.round(state.totalSeconds / 60);
    const bezelMatchIdx = state.isStopwatch ? BEZEL_FACES.indexOf(0) : BEZEL_FACES.indexOf(curMin);
    const isZenithAligned = (state.mode === 'idle') || (bezelMatchIdx === state.zenithFaceIdx);
    const isCustomRatchet = state.mode !== 'idle' && bezelMatchIdx === -1;

    widgetAnchor.classList.toggle('paused', state.mode === 'paused');
    widgetAnchor.classList.toggle('adjusting', state.mode === 'adjusting');
    widgetAnchor.classList.toggle('done', state.mode === 'done');
    widgetAnchor.classList.toggle('zenith-aligned', isZenithAligned);
    widgetAnchor.classList.toggle('custom-ratchet', isCustomRatchet);

    // 4 Bezel Faces Zenith highlight
    bezelFaceEls.forEach((el, idx) => {
      el.classList.toggle('is-zenith', idx === state.zenithFaceIdx && !isCustomRatchet);
    });

    // Dead-center time & minimal status (optical centered round colon matching native Apple SF Mono!)
    dialLed.classList.toggle('on', state.mode === 'running' || state.mode === 'done');
    dialTime.classList.remove('is-infinity');

    if (state.mode === 'idle') {
      const zMin = BEZEL_FACES[state.zenithFaceIdx];
      dialStatusText.textContent = state.idleDisplay === 'clock' ? 'NEUTRAL' : 'READY';
      if (state.idleDisplay === 'clock') {
        renderDialPair(wc.hh, wc.mm, true);
        dialSub.textContent = zMin === 0 ? '∞ READY' : `${pad2(zMin)}M READY`;
      } else {
        if (zMin === 0) renderDialPair('00', '00', false);
        else renderDialPair(pad2(zMin), '00', false);
        dialSub.textContent = clockStr;
      }
    } else if (state.isStopwatch) {
      dialSub.textContent = clockStr;
      if (state.mode === 'adjusting') {
        dialTime.textContent = '∞';
        dialTime.classList.add('is-infinity');
        dialStatusText.textContent = '∞ STOPWATCH';
      } else {
        const [a, b] = fmtStopwatch(state.elapsedSeconds).split(':');
        renderDialPair(a, b, false);
        if (state.mode === 'running') {
          dialStatusText.textContent = state.elapsedSeconds >= 3600 ? 'UP · HRS' : 'COUNT UP';
        } else if (state.mode === 'paused') {
          dialStatusText.textContent = 'PINNED';
        } else {
          dialStatusText.textContent = 'COMPLETE';
        }
      }
    } else {
      const [a, b] = fmtMMSS(state.remainingSeconds).split(':');
      renderDialPair(a, b, false);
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
      if (state.isStopwatch) {
        if (state.mode === 'adjusting') litTeeth = 60;
        else if (state.mode === 'running' || state.mode === 'paused') {
          const secMod = Math.floor(state.elapsedSeconds) % 60;
          litTeeth = (secMod === 0 && state.elapsedSeconds >= 1) ? 60 : Math.max(1, secMod);
        }
      } else if (state.mode === 'idle') {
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
      menubarStatus.textContent = state.isStopwatch
        ? `▲ ${fmtStopwatch(state.elapsedSeconds)}`
        : `● ${fmtMMSS(state.remainingSeconds)}`;
    } else if (state.mode === 'paused') {
      menubarLed.classList.add('paused');
      menubarStatus.textContent = state.isStopwatch
        ? `❚❚ ▲ ${fmtStopwatch(state.elapsedSeconds)}`
        : `❚❚ ${fmtMMSS(state.remainingSeconds)}`;
    } else if (state.mode === 'adjusting') {
      menubarStatus.textContent = state.isStopwatch
        ? '◎ ∞'
        : `◎ ${fmtMMSS(state.remainingSeconds)}`;
    } else if (state.mode === 'done') {
      menubarLed.classList.add('done');
      menubarStatus.textContent = '◉ 00:00';
    } else {
      menubarStatus.textContent = `NEUTRAL · ${clockStr}`;
    }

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
     8. UNDO RECOVERY (Minimalist: No Bottom Floating Pills!)
     ============================================================== */
  function armUndoWindow() {
    clearTimeout(state.undoHideTimer);
    if (!state.undoSnapshot) return;
    state.undoHideTimer = setTimeout(() => {
      state.undoSnapshot = null;
    }, 4400);
  }
  function clearUndoWindow() {
    clearTimeout(state.undoHideTimer);
    state.undoSnapshot = null;
  }

  function performUndo() {
    if (!state.undoSnapshot) return;
    cancelAutoEngage();
    state.lastDialClickAt = 0;
    state.preDialClickSnapshot = null;
    const s = state.undoSnapshot;
    clearUndoWindow();
    state.mode = s.mode;
    state.isStopwatch = Boolean(s.isStopwatch);
    state.totalSeconds = s.totalSeconds;
    state.remainingSeconds = s.remainingSeconds;
    state.elapsedSeconds = s.elapsedSeconds || 0;
    state.fluidMinutes = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, s.remainingSeconds / 60);
    state.lastTickAt = performance.now();
    if (typeof s.zenithFaceIdx === 'number') rotateBezelToZenith(s.zenithFaceIdx, false);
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
    state.tpDwellBaseRatio = 0;
    state.tpDwellDuration = 0;
    state.tpLockPushAccum = 0;
    state.tpScrollAudioAccum = 0;
    state.tpBypassDetentSlot = null;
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
    state.lastDialClickAt = 0;
    state.preDialClickSnapshot = null;

    const faceIdx = explicitFaceIdx !== null ? explicitFaceIdx : BEZEL_FACES.indexOf(targetMin);

    if (state.mode === 'running' || state.mode === 'paused') {
      state.undoSnapshot = {
        mode: state.mode,
        isStopwatch: state.isStopwatch,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        elapsedSeconds: state.elapsedSeconds,
        zenithFaceIdx: state.zenithFaceIdx,
      };
      armUndoWindow();
    } else {
      clearUndoWindow();
    }

    if (targetMin === 0) {
      state.isStopwatch = true;
      state.elapsedSeconds = 0;
      state.fluidMinutes = STOPWATCH_SLOT;
    } else {
      state.isStopwatch = false;
      state.totalSeconds = targetMin * 60;
      state.remainingSeconds = targetMin * 60;
      state.fluidMinutes = targetMin;
    }
    state.mode = 'running';
    state.lastTickAt = performance.now();

    if (faceIdx !== -1) rotateBezelToZenith(faceIdx, true);
    else {
      phys.bounceVelY = state.motionVariant === 'tight-all' ? -0.9 : -2.0;
      audio.playDetentSnap(targetMin === 0 ? 60 : targetMin);
    }

    bumpDigits(true);
    updateUI();
    saveState();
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
      state.fluidMinutes = state.isStopwatch ? STOPWATCH_SLOT : Math.round(state.remainingSeconds / 60);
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
    state.engageStartAt = performance.now() + ENGAGE_IDLE_WAIT_MS;
    state.engageTimerId = setTimeout(() => {
      state.engageTimerId = null;
      state.engageStartAt = 0;
      lockArc.classList.remove('sweeping');
      lockArc.style.strokeDashoffset = '433.54';
      if (state.mode === 'adjusting') {
        if (state.isStopwatch) {
          state.elapsedSeconds = 0;
          state.fluidMinutes = STOPWATCH_SLOT;
        } else {
          const finalMin = Math.max(MIN_MIN, Math.min(MAX_MIN, Math.round(state.remainingSeconds / 60)));
          state.totalSeconds = finalMin * 60;
          state.remainingSeconds = finalMin * 60;
          state.fluidMinutes = finalMin;
        }
        state.mode = 'running';
        state.lastTickAt = performance.now();
        clearScrollStrain();
        audio.playClutchLock();
        if (state.undoSnapshot) armUndoWindow();
        updateUI();
        saveState();
      }
    }, ENGAGE_IDLE_WAIT_MS + ENGAGE_SWEEP_MS);
  }

  function enterAdjustingMode(snapshotIfActive = true) {
    if (state.mode === 'adjusting') return;
    state.lastDialClickAt = 0;
    state.preDialClickSnapshot = null;
    if (snapshotIfActive && (state.mode === 'running' || state.mode === 'paused')) {
      state.undoSnapshot = {
        mode: state.mode,
        isStopwatch: state.isStopwatch,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        elapsedSeconds: state.elapsedSeconds,
        zenithFaceIdx: state.zenithFaceIdx,
      };
    } else {
      clearUndoWindow();
    }
    if (state.mode === 'idle') {
      const zMin = BEZEL_FACES[state.zenithFaceIdx];
      if (zMin === 0) {
        state.isStopwatch = true;
        state.elapsedSeconds = 0;
        state.fluidMinutes = STOPWATCH_SLOT;
      } else {
        state.isStopwatch = false;
        state.remainingSeconds = zMin * 60;
        state.totalSeconds = zMin * 60;
        state.fluidMinutes = zMin;
      }
    } else if (state.isStopwatch) {
      state.fluidMinutes = STOPWATCH_SLOT;
    } else {
      const startMin = Math.max(1, Math.round(state.remainingSeconds / 60));
      state.remainingSeconds = startMin * 60;
      state.totalSeconds = startMin * 60;
      state.fluidMinutes = startMin;
    }
    state.mode = 'adjusting';
  }

  function computeHarmonicScaleIdx(minuteVal, dir) {
    const now = performance.now();
    if (now - state.lastStepCommitAt > 820) {
      state.scrollStreak = 0;
    } else {
      state.scrollStreak = Math.max(-3, Math.min(8, state.scrollStreak + dir));
    }
    state.lastStepCommitAt = now;

    const sorted = FIXED_KEY_GEARS;
    let zoneBase = 4;
    if (sorted[0] > 0 && minuteVal <= sorted[0]) zoneBase = 1;
    else if (sorted[1] > 0 && minuteVal <= sorted[1]) zoneBase = 2;
    else if (sorted[2] > 0 && minuteVal <= sorted[2]) zoneBase = 3;

    return Math.max(0, Math.min(12, zoneBase + state.scrollStreak));
  }

  function emitWheelScrollTick(dir, subtle = false) {
    const curMin = state.isStopwatch ? MAX_MIN : Math.max(1, Math.round(state.remainingSeconds / 60));
    const scaleIdx = computeHarmonicScaleIdx(curMin, dir);
    audio.playToothTick(dir, subtle, scaleIdx);
  }

  function accumulateTrackpadScrollTick(signed, dir) {
    state.tpScrollAudioAccum += signed;
    const pxPerTick = 18;
    if (Math.abs(state.tpScrollAudioAccum) >= pxPerTick) {
      const steps = Math.floor(Math.abs(state.tpScrollAudioAccum) / pxPerTick);
      state.tpScrollAudioAccum -= steps * pxPerTick * Math.sign(state.tpScrollAudioAccum);
      emitWheelScrollTick(dir, true);
    }
  }

  function commitMinuteValue(nextMin, dir, subtleSound = false) {
    if (state.mode !== 'adjusting') enterAdjustingMode(true);
    const clamped = Math.max(MIN_MIN, Math.min(STOPWATCH_SLOT, nextMin));
    const prevSlot = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, Math.round(state.remainingSeconds / 60));
    if (clamped === prevSlot) {
      phys.targetStrainZ = dir * 3.5;
      setTimeout(() => { phys.targetStrainZ = 0; }, 100);
      emitWheelScrollTick(dir, subtleSound);
      return false;
    }

    state.tpScrollAudioAccum = 0;

    if (clamped > MAX_MIN) {
      // Entered ∞ Stopwatch slot!
      state.isStopwatch = true;
      state.elapsedSeconds = 0;
      state.fluidMinutes = STOPWATCH_SLOT;
      const dwellMs = computeAdaptiveDwellMs();
      const now = performance.now();
      state.tpDwellDuration = dwellMs;
      state.tpDwellUntil = now + dwellMs;
      state.tpDwellBaseRatio = 0;
      state.mouseDwellUntil = now + dwellMs;
      state.tpDetentEscapeAccum = 0;
      state.tpBypassDetentSlot = null;
      state.scrollStreak = 0;
      state.lastStepCommitAt = now;
      const infIdx = BEZEL_FACES.indexOf(0);
      if (infIdx !== -1) rotateBezelToZenith(infIdx, false);
      audio.playDetentSnap(60);
      bumpDigits(true);
      updateUI();
      scheduleAutoEngage();
      return true;
    }

    state.isStopwatch = false;
    state.remainingSeconds = clamped * 60;
    state.totalSeconds = clamped * 60;
    state.fluidMinutes = clamped;
    if (state.tpBypassDetentSlot !== clamped) {
      state.tpBypassDetentSlot = null;
    }

    const detents = getAllDetentMinutes();
    const isDetent = detents.includes(clamped);
    const bezelIdx = BEZEL_FACES.indexOf(clamped);

    if (isDetent) {
      const dwellMs = computeAdaptiveDwellMs();
      const now = performance.now();
      state.tpDwellDuration = dwellMs;
      state.tpDwellUntil = now + dwellMs;
      state.tpDwellBaseRatio = 0;
      state.mouseDwellUntil = now + dwellMs;
      state.tpDetentEscapeAccum = 0;
      state.tpBypassDetentSlot = null;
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

  /* ENGINE A: NOTCHED SCROLL-WHEEL MOUSE (1 notch = 1 tooth; scroll sound ALWAYS fires!) */
  function handleMouseWheelNotch(e, now) {
    const signed = getSignedWheelDelta(e);
    const dir = Math.sign(signed);
    if (dir === 0) return;

    if (e.shiftKey) {
      enterAdjustingMode(true);
      const curSlot = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, Math.round(state.remainingSeconds / 60));
      const detents = [...getAllDetentMinutes(), STOPWATCH_SLOT];
      let target;
      if (dir > 0) target = detents.find((m) => m > curSlot) ?? STOPWATCH_SLOT;
      else target = [...detents].reverse().find((m) => m < curSlot) ?? detents[0];
      commitMinuteValue(target, dir, false);
      return;
    }

    if (state.mode === 'running') {
      const prev = state.mouseLockResist;
      if (prev && prev.dir === dir && (now - prev.at) <= MOUSE_BREAKOUT_WINDOW_MS) {
        state.mouseLockResist = null;
        clearScrollStrain();
        enterAdjustingMode(true);
        emitWheelScrollTick(dir, false);
        updateUI();
        scheduleAutoEngage();
        return;
      }
      state.mouseLockResist = { dir, at: now };
      emitWheelScrollTick(dir, false);
      phys.targetStrainZ = dir * 5.2;
      showTension(0.5);
      setTimeout(() => { phys.targetStrainZ = 0; hideTension(); }, 180);
      return;
    }

    enterAdjustingMode(true);
    const curSlot = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, Math.round(state.remainingSeconds / 60));
    const detents = getAllDetentMinutes();
    const onDetent = state.isStopwatch || detents.includes(curSlot);

    if (onDetent) {
      if (now < state.mouseDwellUntil) {
        emitWheelScrollTick(dir, false);
        phys.targetStrainZ = dir * 4.6;
        showTension(0.45);
        setTimeout(() => { phys.targetStrainZ = 0; }, 110);
        clearTimeout(state._mTensionTimer);
        state._mTensionTimer = setTimeout(hideTension, 260);
        scheduleAutoEngage();
        return;
      }
      const prev = state.mouseDetentResist;
      if (prev && prev.min === curSlot && prev.dir === dir && (now - prev.at) <= MOUSE_BREAKOUT_WINDOW_MS) {
        state.mouseDetentResist = null;
        clearScrollStrain();
        commitMinuteValue(curSlot + dir, dir, false);
        return;
      }
      state.mouseDetentResist = { min: curSlot, dir, at: now };
      emitWheelScrollTick(dir, false);
      phys.targetStrainZ = dir * 5.2;
      showTension(0.6);
      setTimeout(() => { phys.targetStrainZ = 0; }, 120);
      clearTimeout(state._mTensionTimer);
      state._mTensionTimer = setTimeout(hideTension, 420);
      scheduleAutoEngage();
      return;
    }

    state.mouseDetentResist = null;
    commitMinuteValue(curSlot + dir, dir, false);
  }

  /* ENGINE B: MAC TRACKPAD (1:1 Fluid Direct-Follow Dial + Always-On Scroll Sound!) */
  function handleTrackpadFluid(e, now) {
    let signed = getSignedWheelDelta(e);
    signed = Math.max(-55, Math.min(55, signed));
    const dir = Math.sign(signed);
    if (dir === 0) return;

    if (state.lastWheelDir !== 0 && dir !== state.lastWheelDir && Math.abs(signed) < 2.4 && (now - state.lastWheelDirAt) < 120) {
      return;
    }
    if (Math.abs(signed) >= 2.4) {
      state.lastWheelDir = dir;
      state.lastWheelDirAt = now;
    }

    if (state.mode === 'running') {
      state.tpLockPushAccum += signed;
      const wakeThreshold = 68;
      const ratio = Math.min(1, Math.abs(state.tpLockPushAccum) / wakeThreshold);
      phys.targetStrainZ = Math.sign(state.tpLockPushAccum) * ratio * 5.2;
      phys.targetRatchetVisualAngle = Math.sign(state.tpLockPushAccum) * ratio * 8;
      showTension(ratio);

      if (Math.abs(state.tpLockPushAccum) < wakeThreshold) {
        accumulateTrackpadScrollTick(signed, dir);
        clearTimeout(state._tpWakeReset);
        state._tpWakeReset = setTimeout(() => {
          state.tpLockPushAccum = 0;
          state.tpScrollAudioAccum = 0;
          phys.targetStrainZ = 0;
          phys.targetRatchetVisualAngle = 0;
          hideTension();
        }, 220);
        return;
      }

      clearScrollStrain();
      enterAdjustingMode(true);
      state.tpBypassDetentSlot = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, Math.round(state.remainingSeconds / 60));
      emitWheelScrollTick(dir, true);
      updateUI();
      scheduleAutoEngage();
      return;
    }

    enterAdjustingMode(true);
    const curInt = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, Math.round(state.remainingSeconds / 60));
    const detents = getAllDetentMinutes();
    const onDetent = (state.isStopwatch || detents.includes(curInt)) && (state.tpBypassDetentSlot !== curInt);

    const atBlockedBoundary = (curInt >= STOPWATCH_SLOT && dir > 0) || (curInt <= MIN_MIN && dir < 0);
    if (onDetent && atBlockedBoundary) {
      hideTension();
      state.tpDetentEscapeAccum = 0;
      state.tpDwellBaseRatio = 0;
      phys.targetStrainZ = dir * 3.2;
      clearTimeout(state._tpDetentDecay);
      state._tpDetentDecay = setTimeout(() => { phys.targetStrainZ = 0; }, 120);
      accumulateTrackpadScrollTick(signed, dir);
      scheduleAutoEngage();
      return;
    }

    if (onDetent && now < state.tpDwellUntil) {
      const dwellSpan = Math.max(10, state.tpDwellDuration || BASE_DETENT_DWELL_MS);
      const dwellFrac = Math.max(0, Math.min(1, 1 - (state.tpDwellUntil - now) / dwellSpan));
      const ratio = Math.max(state.tpDwellBaseRatio, dwellFrac * 0.40);
      state.tpDwellBaseRatio = ratio;
      phys.targetStrainZ = dir * (1.2 + ratio * 3.8);
      phys.targetRatchetVisualAngle = dir * (1.5 + ratio * 3.5);
      showTension(ratio);
      accumulateTrackpadScrollTick(signed, dir);
      scheduleAutoEngage();
      clearTimeout(state._tpDetentDecay);
      state._tpDetentDecay = setTimeout(() => {
        phys.targetStrainZ = 0;
        phys.targetRatchetVisualAngle = 0;
        hideTension();
        state.tpDetentEscapeAccum = 0;
        state.tpDwellBaseRatio = 0;
        state.tpDwellDuration = 0;
      }, 220);
      return;
    }

    if (onDetent) {
      const escapeThreshold = 58;
      state.tpDetentEscapeAccum += signed;
      const escFrac = Math.min(1, Math.abs(state.tpDetentEscapeAccum) / escapeThreshold);
      const ratio = state.tpDwellBaseRatio + (1 - state.tpDwellBaseRatio) * escFrac;
      phys.targetStrainZ = Math.sign(state.tpDetentEscapeAccum) * ratio * 5.2;
      phys.targetRatchetVisualAngle = Math.sign(state.tpDetentEscapeAccum) * ratio * 5.0;
      showTension(ratio);

      if (Math.abs(state.tpDetentEscapeAccum) >= escapeThreshold) {
        const escDir = Math.sign(state.tpDetentEscapeAccum);
        clearScrollStrain();
        commitMinuteValue(curInt + escDir, escDir, true);
        return;
      }

      accumulateTrackpadScrollTick(signed, dir);
      scheduleAutoEngage();
      clearTimeout(state._tpDetentDecay);
      state._tpDetentDecay = setTimeout(() => {
        phys.targetStrainZ = 0;
        phys.targetRatchetVisualAngle = 0;
        hideTension();
        state.tpDetentEscapeAccum = 0;
        state.tpDwellBaseRatio = 0;
        state.tpDwellDuration = 0;
      }, 220);
      return;
    }

    // Smooth 1:1 continuous direct-following (1..60, plus 61 = ∞ Stopwatch)
    hideTension();
    const pxPerMinute = 22;
    const prevInt = Math.round(state.fluidMinutes);
    state.fluidMinutes = Math.max(MIN_MIN, Math.min(STOPWATCH_SLOT, state.fluidMinutes + signed / pxPerMinute));
    const nextInt = Math.round(state.fluidMinutes);

    const fracOffset = state.fluidMinutes - nextInt;
    phys.targetRatchetVisualAngle = fracOffset * 6;

    if (nextInt !== prevInt) {
      const stepDir = Math.sign(nextInt - prevInt);
      const target = prevInt + stepDir;
      state.fluidMinutes = target;
      if (target > MAX_MIN || detents.includes(target)) {
        phys.targetRatchetVisualAngle = 0;
      }
      commitMinuteValue(target, stepDir, true);
    } else {
      const atLower = state.fluidMinutes <= MIN_MIN + 0.01 && signed < 0;
      const atUpper = state.fluidMinutes >= STOPWATCH_SLOT - 0.01 && signed > 0;
      if (atLower || atUpper) accumulateTrackpadScrollTick(signed, dir);
      scheduleAutoEngage();
    }
  }

  function isPointInChassis(clientX, clientY) {
    const rect = cubeShell.getBoundingClientRect();
    if (clientX < rect.left || clientX > rect.right || clientY < rect.top || clientY > rect.bottom) {
      return false;
    }
    const r = parseFloat(getComputedStyle(cubeShell).borderRadius) || 0;
    const dx = Math.max(rect.left + r - clientX, 0, clientX - (rect.right - r));
    const dy = Math.max(rect.top + r - clientY, 0, clientY - (rect.bottom - r));
    return dx * dx + dy * dy <= r * r;
  }

  function handleWidgetWheel(e) {
    if (!isPointInChassis(e.clientX, e.clientY)) return;
    e.preventDefault();
    audio.ensure();
    if (Math.abs(e.deltaY) < 0.4) return;

    const now = performance.now();
    detectInputHardware(e, now);
    const engine = getActiveInputEngine();

    if (engine === 'mouse') handleMouseWheelNotch(e, now);
    else handleTrackpadFluid(e, now);

    const tag = state.inputMode === 'auto' ? 'AUTO' : 'LOCK';
    deviceText.textContent = `${tag}: ${engine === 'mouse' ? 'MOUSE' : 'TRACKPAD'}`;
  }

  /* ==============================================================
     11. CENTRAL PUSH-CLUTCH (Single-Click Pause, Double-Click -> Clock!)
     ============================================================== */
  function pressClutchDown() {
    widgetAnchor.classList.add('clutch-pressed');
    phys.targetPressDepth = 1;
    audio.playKeyDown(true);
  }

  function switchToClockMode() {
    widgetAnchor.classList.remove('clutch-pressed');
    phys.targetPressDepth = 0;
    cancelAutoEngage();
    clearScrollStrain();

    if (state.preDialClickSnapshot) {
      state.undoSnapshot = state.preDialClickSnapshot;
      state.preDialClickSnapshot = null;
      armUndoWindow();
    } else if (state.mode === 'running' || state.mode === 'paused') {
      state.undoSnapshot = {
        mode: state.mode,
        isStopwatch: state.isStopwatch,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        elapsedSeconds: state.elapsedSeconds,
        zenithFaceIdx: state.zenithFaceIdx,
      };
      armUndoWindow();
    }

    state.idleDisplay = 'clock';
    state.mode = 'idle';
    const zMin = BEZEL_FACES[state.zenithFaceIdx];
    state.isStopwatch = zMin === 0;
    if (zMin > 0) {
      state.totalSeconds = zMin * 60;
      state.remainingSeconds = state.totalSeconds;
      state.fluidMinutes = zMin;
    } else {
      state.elapsedSeconds = 0;
      state.fluidMinutes = STOPWATCH_SLOT;
    }
    audio.playPlungerPop();
    phys.bounceVelY = -1.6;
    updateUI();
    saveState();
  }

  function handleDialTap() {
    const now = performance.now();
    if (state.mode !== 'idle' && (now - state.lastDialClickAt) <= DIAL_DBL_CLICK_MS) {
      state.lastDialClickAt = 0;
      switchToClockMode();
      return;
    }
    if (state.mode === 'running' || state.mode === 'paused') {
      state.preDialClickSnapshot = {
        mode: state.mode,
        isStopwatch: state.isStopwatch,
        totalSeconds: state.totalSeconds,
        remainingSeconds: state.remainingSeconds,
        elapsedSeconds: state.elapsedSeconds,
        zenithFaceIdx: state.zenithFaceIdx,
      };
    } else {
      state.preDialClickSnapshot = null;
    }
    state.lastDialClickAt = now;
    releaseClutchAndToggle();
  }

  function releaseClutchAndToggle() {
    widgetAnchor.classList.remove('clutch-pressed');
    phys.targetPressDepth = 0;
    clearScrollStrain();
    clearUndoWindow();

    if (state.mode === 'done') {
      state.mode = 'idle';
      const zMin = BEZEL_FACES[state.zenithFaceIdx];
      state.isStopwatch = zMin === 0;
      if (zMin > 0) {
        state.remainingSeconds = zMin * 60;
        state.totalSeconds = state.remainingSeconds;
        state.fluidMinutes = zMin;
      } else {
        state.elapsedSeconds = 0;
        state.fluidMinutes = STOPWATCH_SLOT;
      }
      audio.playPlungerPop();
      phys.bounceVelY = -1.8;
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'adjusting') {
      cancelAutoEngage();
      if (!state.isStopwatch) {
        const finalMin = Math.max(MIN_MIN, Math.min(MAX_MIN, Math.round(state.remainingSeconds / 60)));
        state.totalSeconds = finalMin * 60;
        state.remainingSeconds = finalMin * 60;
      }
      state.mode = 'running';
      state.lastTickAt = performance.now();
      audio.playPlungerPop();
      phys.bounceVelY = -1.6;
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'idle') {
      const zMin = BEZEL_FACES[state.zenithFaceIdx];
      if (zMin === 0) {
        state.isStopwatch = true;
        state.elapsedSeconds = 0;
        state.fluidMinutes = STOPWATCH_SLOT;
      } else {
        state.isStopwatch = false;
        state.totalSeconds = zMin * 60;
        state.remainingSeconds = zMin * 60;
        state.fluidMinutes = zMin;
      }
      state.mode = 'running';
      state.lastTickAt = performance.now();
      audio.playPlungerPop();
      phys.bounceVelY = -1.8;
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'running') {
      state.mode = 'paused';
      audio.playPlungerInsert();
      phys.bounceVelY = 2.6;
      updateUI(); saveState();
      return;
    }
    if (state.mode === 'paused') {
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
    widgetMotion.focus({ preventScroll: true });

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
      handleDialTap();
    }
  }

  widgetMotion.addEventListener('pointerup', endPointer);
  widgetMotion.addEventListener('pointercancel', endPointer);
  widgetMotion.addEventListener('wheel', handleWidgetWheel, { passive: false });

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

    const focused = document.activeElement === widgetMotion;

    if (focused && !e.metaKey && !e.ctrlKey && !e.altKey) {
      const num = parseKeyGearNum(e);
      if (num >= 1 && num <= 4) {
        e.preventDefault();
        if (e.repeat || state.heldKeys.has(`gear-${num}`)) return;
        state.heldKeys.add(`gear-${num}`);
        audio.playKeyDown(false);

        const targetMin = FIXED_KEY_GEARS[num - 1];
        const curMin = Math.round(state.totalSeconds / 60);
        const same = (targetMin === 0 && state.isStopwatch) || (targetMin > 0 && !state.isStopwatch && curMin === targetMin);
        if (state.mode === 'running' && same) {
          phys.bounceVelY = -2.4;
          bumpDigits(true);
        } else {
          engageGearMinutes(targetMin);
        }
        return;
      }
    }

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
      const curSlot = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, Math.round(state.remainingSeconds / 60));
      commitMinuteValue(curSlot + 1, 1, false);
    } else if (e.key === 'ArrowDown' || e.key === 'ArrowLeft') {
      e.preventDefault();
      enterAdjustingMode(true);
      const curSlot = state.isStopwatch ? STOPWATCH_SLOT : Math.max(1, Math.round(state.remainingSeconds / 60));
      commitMinuteValue(curSlot - 1, -1, false);
    } else if (e.key === 'Escape') {
      if (state.undoSnapshot) performUndo();
      else if (state.mode === 'done' || state.mode === 'paused') {
        switchToClockMode();
      } else if (labDrawer.classList.contains('open')) {
        toggleLab(false);
      }
    } else if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z') {
      if (state.undoSnapshot) { e.preventDefault(); performUndo(); }
    }
  });

  window.addEventListener('keyup', (e) => {
    if (e.code === 'Space' && state.heldKeys.has('Space')) {
      state.heldKeys.delete('Space');
      handleDialTap();
      return;
    }

    const num = parseKeyGearNum(e);
    if (num >= 1 && num <= 4 && state.heldKeys.has(`gear-${num}`)) {
      state.heldKeys.delete(`gear-${num}`);
      audio.playKeyUp(false);
    }
  });

  window.addEventListener('blur', () => {
    state.heldKeys.clear();
    widgetAnchor.classList.remove('clutch-pressed');
    phys.targetPressDepth = 0;
  });

  /* ==============================================================
     14. PHYSICS & TIMER LOOP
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

      if (state.isStopwatch) {
        state.elapsedSeconds += dSec;
        const whole = Math.floor(state.elapsedSeconds);
        if (whole !== lastDispSec) {
          lastDispSec = whole;
          updateUI();
          if (whole % 5 === 0) saveState();
        }
      } else {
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

    const lerp = (a, b, f) => a + (b - a) * Math.min(1, 1 - Math.pow(Math.max(0.001, 1 - f), dt * 60));
    phys.dragSwayZ = lerp(phys.dragSwayZ, phys.targetDragSwayZ, 0.24);
    phys.dragLift = lerp(phys.dragLift, phys.targetDragLift, 0.24);
    phys.strainZ = lerp(phys.strainZ, phys.targetStrainZ, 0.34);
    phys.pressDepth = lerp(phys.pressDepth, phys.targetPressDepth, 0.42);
    phys.ratchetVisualAngle = lerp(phys.ratchetVisualAngle, phys.targetRatchetVisualAngle, 0.34);

    if (dragState && dragState.moved) {
      phys.targetDragSwayZ = lerp(phys.targetDragSwayZ, 0, 0.18);
    }

    const k = state.motionVariant === 'tight-all' ? 920 : 360;
    const damp = state.motionVariant === 'tight-all' ? 58 : 22;
    const rForce = (phys.targetShellRollZ - phys.shellRollZ) * k;
    phys.shellVelZ = (phys.shellVelZ + rForce * dt) * Math.exp(-damp * dt);
    phys.shellRollZ += phys.shellVelZ * dt;
    if (Math.abs(phys.targetShellRollZ - phys.shellRollZ) < 0.08 && Math.abs(phys.shellVelZ) < 0.4) {
      phys.shellRollZ = phys.targetShellRollZ;
      phys.shellVelZ = 0;
    }
    phys.screenCounterZ = -phys.shellRollZ;

    const bForce = (0 - phys.bounceY) * 460;
    phys.bounceVelY = (phys.bounceVelY + bForce * dt) * Math.exp(-36 * dt);
    phys.bounceY += phys.bounceVelY * dt;

    widgetAnchor.style.transform =
      `translate3d(calc(-50% + ${state.posX.toFixed(1)}px), calc(-50% + ${(state.posY + phys.bounceY).toFixed(1)}px), 0)`;

    const rz = phys.dragSwayZ + phys.strainZ;
    const scale = 1 + phys.dragLift * 0.035 - phys.pressDepth * 0.036;
    const ty = -phys.dragLift * 8 + phys.pressDepth * 3.5;

    widgetMotion.style.transform =
      `translateY(${ty.toFixed(2)}px) scale(${scale.toFixed(4)}) rotateZ(${rz.toFixed(2)}deg)`;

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

  // Custom 4-side Preset Editor (1–60 or 0/∞ for Stopwatch!)
  presetInputs.forEach((inp) => {
    const commitInput = () => {
      const faceIdx = Number(inp.dataset.face);
      const raw = inp.value.trim();
      let val;
      if (raw === '∞' || raw === '0') {
        val = 0;
      } else {
        val = parseInt(raw, 10);
        if (Number.isNaN(val)) val = BEZEL_FACES[faceIdx];
        val = Math.max(0, Math.min(MAX_MIN, val));
      }
      BEZEL_FACES[faceIdx] = val;
      inp.value = val === 0 ? '∞' : String(val);
      syncPresetsToDOM();
      if (state.mode === 'idle' && faceIdx === state.zenithFaceIdx) {
        state.isStopwatch = val === 0;
        if (val > 0) {
          state.totalSeconds = val * 60;
          state.remainingSeconds = val * 60;
          state.fluidMinutes = val;
        } else {
          state.elapsedSeconds = 0;
          state.fluidMinutes = STOPWATCH_SLOT;
        }
      }
      audio.ensure();
      audio.playDetentSnap(val === 0 ? 60 : val);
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
      state.isStopwatch = false;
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
    cancelAutoEngage(); clearUndoWindow();
    state.isStopwatch = false;
    state.totalSeconds = 5 * 60;
    state.remainingSeconds = 4;
    state.mode = 'running';
    state.lastTickAt = performance.now();
    const shortIdx = BEZEL_FACES.findIndex((m) => m > 0);
    rotateBezelToZenith(shortIdx >= 0 ? shortIdx : 2, false);
    audio.playToothTick(1);
    updateUI(); toggleLab(false);
  });

  toNeutralBtn.addEventListener('click', () => {
    audio.ensure();
    switchToClockMode();
    toggleLab(false);
  });

  centerWidgetBtn.addEventListener('click', () => {
    audio.ensure();
    state.posX = 0; state.posY = 0;
    phys.bounceVelY = -3.8;
    audio.playDeskSettle();
    saveState();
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
