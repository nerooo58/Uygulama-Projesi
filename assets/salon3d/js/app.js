import * as THREE from 'three';
import { CSS3DRenderer, CSS3DObject } from 'three/addons/renderers/CSS3DRenderer.js';
import { buildCinemaRoom } from './cinema_room.js';
import { SalonAvatarInstance } from './characters.js';
import { createSalonControls } from './controls.js';

const webglLayer = document.getElementById('webgl-layer');
const css3dLayer = document.getElementById('css3d-layer');
const ytShell = document.getElementById('yt-screen-shell');
const lookSurface = document.getElementById('look-surface');
const joystickZone = document.getElementById('joystick-zone');
const joystickKnob = document.getElementById('joystick-knob');
const crosshairEl = document.getElementById('crosshair');
const targetHintEl = document.getElementById('target-hint');
const standBtn = document.getElementById('stand-btn');
const contextBtn = document.getElementById('context-btn');
const statusPillEl = document.getElementById('status-pill');

function postToFlutter(payload) {
  try {
    if (window.EnanoBridge && typeof window.EnanoBridge.postMessage === 'function') {
      window.EnanoBridge.postMessage(JSON.stringify(payload));
    }
  } catch {}
}

function showStatusPill(text, durationMs = 2600) {
  if (!text) {
    statusPillEl.classList.remove('visible');
    return;
  }
  statusPillEl.textContent = text;
  statusPillEl.classList.add('visible');
  if (durationMs > 0) {
    clearTimeout(showStatusPill._timer);
    showStatusPill._timer = setTimeout(() => {
      statusPillEl.classList.remove('visible');
    }, durationMs);
  }
}

function isSoftwareWebGL() {
  try {
    const probe = document.createElement('canvas');
    const gl = probe.getContext('webgl2') || probe.getContext('webgl');
    if (!gl) return true;
    const ext = gl.getExtension('WEBGL_debug_renderer_info');
    if (ext) {
      const r = String(gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) || '');
      if (/SwiftShader|llvmpipe|Software Rasterizer/i.test(r)) return true;
    }
    return false;
  } catch {
    return false;
  }
}

const softGl = isSoftwareWebGL();
const isAndroidWebView = /Android/i.test(navigator.userAgent || '');
const deviceMemoryGb = Number(navigator.deviceMemory || (isAndroidWebView ? 3 : 8));
const lowTierDevice = softGl || deviceMemoryGb <= 3;
const midTierDevice = !lowTierDevice && (isAndroidWebView || deviceMemoryGb <= 6);

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x070916);
scene.fog = new THREE.FogExp2(0x070916, 0.014);

const camera = new THREE.PerspectiveCamera(
  60,
  Math.max(1, window.innerWidth) / Math.max(1, window.innerHeight),
  0.1,
  36,
);
camera.rotation.order = 'YXZ';

const renderer = new THREE.WebGLRenderer({
  antialias: !lowTierDevice,
  powerPreference: 'high-performance',
  precision: 'mediump',
  stencil: false,
});
const rawDpr = window.devicePixelRatio || 1;
const targetPixelRatio = softGl
  ? 0.72
  : (lowTierDevice
    ? Math.min(rawDpr, 0.88)
    : (midTierDevice ? Math.min(rawDpr, 1.15) : Math.min(rawDpr, 1.35)));
renderer.setPixelRatio(targetPixelRatio);
renderer.setSize(window.innerWidth, window.innerHeight);
renderer.toneMapping = THREE.NoToneMapping;
renderer.shadowMap.enabled = false;
webglLayer.appendChild(renderer.domElement);

// Lightweight scene lights (no HDR PMREM / no shadow-map pass for smooth 2 GB tablet performance)
const hemiLight = new THREE.HemisphereLight(0x6e85ff, 0x17142e, 0.80);
scene.add(hemiLight);

const overheadLight = new THREE.DirectionalLight(0xb8c6ff, 1.05);
overheadLight.position.set(1.5, 6.0, 2.5);
scene.add(overheadLight);

// CSS3D renderer mounted in sync for YouTube player on front cinema wall
const cssScene = new THREE.Scene();
const cssRenderer = new CSS3DRenderer();
cssRenderer.setSize(window.innerWidth, window.innerHeight);
css3dLayer.appendChild(cssRenderer.domElement);

const room = buildCinemaRoom(scene);
const cssScreenObject = new CSS3DObject(ytShell);
cssScreenObject.position.copy(room.screenCenter);
const ytScreenScale = 12.8 / 1920;
cssScreenObject.scale.set(ytScreenScale, ytScreenScale, 1);
cssScene.add(cssScreenObject);

// YouTube IFrame Player API integration
let ytPlayer = null;
let ytReady = false;
let serverClockOffsetMs = 0;
let isLocalMuted = false;
let isAppPaused = false;
let isFocusMode = false;
let isHudHidden = false;
let isDisposed = false;
let rafId = 0;
let resizeObserver = null;
let preFocusCamera = { x: 0, y: 1.62, z: 5.8, yaw: 0, pitch: -0.04 };
let currentVideoState = {
  videoId: '',
  isPlaying: false,
  positionSec: 0,
  videoSeq: 0,
  updatedAtMs: 0,
};
let pendingVideoState = null;
let lastAppliedVideoSignature = '';
let lastCssSignature = '';

function serverNowMs() {
  return Date.now() + serverClockOffsetMs;
}

function friendlyYouTubeError(code) {
  switch (Number(code)) {
    case 2:
      return 'Geçersiz YouTube bağlantısı. Başka bir video deneyin.';
    case 5:
      return 'Video bu oynatıcıda görüntülenemedi.';
    case 100:
      return 'Bu video kaldırılmış veya gizli yapılmış.';
    case 101:
    case 150:
    case 153:
      return 'Bu video sahibi tarafından harici oynatıcılarda engellenmiş. Başka bir YouTube bağlantısı deneyin.';
    default:
      return 'Video oynatılamadı. İnternet bağlantınızı kontrol edin.';
  }
}

function applyLocalMuteState() {
  if (!ytReady || !ytPlayer) return;
  try {
    if (isLocalMuted && typeof ytPlayer.mute === 'function') {
      ytPlayer.mute();
    } else if (!isLocalMuted && typeof ytPlayer.unMute === 'function') {
      ytPlayer.unMute();
    }
  } catch {}
}

const YT_QUALITY_FALLBACK_ORDER = [
  'highres',
  'hd2160',
  'hd1440',
  'hd720',
  'large',
  'medium',
  'small',
  'tiny',
];
let ytQualityTimers = [];
let ytQualityRetryCount = 0;
let ytLastQualityVideoId = '';

function clearQualityTimers() {
  for (const id of ytQualityTimers) {
    clearTimeout(id);
  }
  ytQualityTimers = [];
}

function chooseBestYouTubeQuality(levels) {
  if (!Array.isArray(levels) || levels.length === 0) {
    return 'hd1080';
  }
  const usable = levels.filter((lvl) => lvl && lvl !== 'auto' && lvl !== 'unknown');
  if (usable.includes('hd1080')) {
    return 'hd1080';
  }
  for (const candidate of YT_QUALITY_FALLBACK_ORDER) {
    if (usable.includes(candidate)) {
      return candidate;
    }
  }
  return usable[0] || 'hd1080';
}

function applyPreferredYouTubeQuality() {
  if (!ytReady || !ytPlayer || isDisposed) return;
  try {
    const levels = typeof ytPlayer.getAvailableQualityLevels === 'function'
      ? ytPlayer.getAvailableQualityLevels()
      : [];
    const targetQuality = chooseBestYouTubeQuality(levels);
    if (typeof ytPlayer.setPlaybackQualityRange === 'function') {
      ytPlayer.setPlaybackQualityRange(targetQuality, targetQuality);
    }
    if (typeof ytPlayer.setPlaybackQuality === 'function') {
      ytPlayer.setPlaybackQuality(targetQuality);
    }
  } catch {}
}

function scheduleYouTubeQualityLock(videoId) {
  if (videoId !== ytLastQualityVideoId) {
    ytLastQualityVideoId = videoId;
    ytQualityRetryCount = 0;
  }
  clearQualityTimers();
  applyPreferredYouTubeQuality();
  ytQualityTimers.push(setTimeout(applyPreferredYouTubeQuality, 700));
  ytQualityTimers.push(setTimeout(applyPreferredYouTubeQuality, 2200));
}

function applyYouTubeState(state, force = false) {
  const nextState = {
    videoId: (state && state.videoId) || '',
    isPlaying: Boolean(state && state.isPlaying),
    positionSec: Math.max(0, Number((state && state.positionSec) || 0)),
    videoSeq: Number((state && state.videoSeq) || 0),
    updatedAtMs: Number((state && state.updatedAtMs) || serverNowMs()),
  };
  const nextSig = `${nextState.videoId}|${nextState.isPlaying}|${nextState.positionSec.toFixed(2)}|${nextState.videoSeq}`;
  if (!force && nextSig === lastAppliedVideoSignature && ytReady) {
    return;
  }

  currentVideoState = nextState;
  const hasVideo = currentVideoState.videoId.length > 0;
  room.setScreenActive(hasVideo, hasVideo ? null : 'Salon sahibi henüz bir video açmadı');

  if (!hasVideo) {
    lastAppliedVideoSignature = nextSig;
    lastCssSignature = '';
    ytLastQualityVideoId = '';
    ytQualityRetryCount = 0;
    clearQualityTimers();
    ytShell.style.opacity = '0';
    ytShell.style.visibility = 'hidden';
    if (ytReady && ytPlayer && typeof ytPlayer.stopVideo === 'function') {
      try {
        ytPlayer.stopVideo();
      } catch {}
    }
    return;
  }

  ytShell.style.opacity = '1';
  ytShell.style.visibility = 'visible';
  if (!ytReady || !ytPlayer) {
    pendingVideoState = currentVideoState;
    return;
  }

  let desiredPos = currentVideoState.positionSec;
  if (currentVideoState.isPlaying && currentVideoState.updatedAtMs > 0) {
    desiredPos += Math.max(0, (serverNowMs() - currentVideoState.updatedAtMs) / 1000);
  }

  const loadedData = typeof ytPlayer.getVideoData === 'function' ? ytPlayer.getVideoData() : null;
  const loadedId = (loadedData && loadedData.video_id) || '';
  const playerState = typeof ytPlayer.getPlayerState === 'function' ? Number(ytPlayer.getPlayerState()) : -1;

  lastAppliedVideoSignature = nextSig;
  lastCssSignature = '';

  if (loadedId !== currentVideoState.videoId) {
    if (currentVideoState.isPlaying && !isAppPaused) {
      ytPlayer.loadVideoById({ videoId: currentVideoState.videoId, startSeconds: desiredPos });
    } else {
      ytPlayer.cueVideoById({ videoId: currentVideoState.videoId, startSeconds: desiredPos });
    }
    scheduleYouTubeQualityLock(currentVideoState.videoId);
    applyLocalMuteState();
    return;
  }

  // Never seek while buffering (3) or unstarted (-1) — that traps slow phones in a 0:00 seek loop.
  if (
    playerState !== 3 &&
    playerState !== -1 &&
    typeof ytPlayer.getCurrentTime === 'function'
  ) {
    const currentPos = Number(ytPlayer.getCurrentTime() || 0);
    const driftTolerance = currentVideoState.isPlaying ? 4.0 : 1.5;
    if (Math.abs(currentPos - desiredPos) > driftTolerance) {
      ytPlayer.seekTo(desiredPos, true);
    }
  }

  applyLocalMuteState();
  if (currentVideoState.isPlaying && !isAppPaused) {
    if (playerState !== 1 && playerState !== 3) {
      ytPlayer.playVideo();
    }
    applyPreferredYouTubeQuality();
  } else if (playerState === 1 || playerState === 3) {
    ytPlayer.pauseVideo();
  }
}

function initYouTubePlayer() {
  if (ytPlayer || !window.YT || !window.YT.Player || isDisposed) return;
  ytPlayer = new window.YT.Player('yt-player-frame', {
    width: '1920',
    height: '780',
    videoId: currentVideoState.videoId || '',
    playerVars: {
      autoplay: 0,
      controls: 0,
      disablekb: 1,
      fs: 0,
      modestbranding: 1,
      rel: 0,
      playsinline: 1,
      vq: 'hd1080',
      origin: window.location.origin,
    },
    events: {
      onReady: () => {
        if (isDisposed) return;
        ytReady = true;
        applyLocalMuteState();
        applyPreferredYouTubeQuality();
        if (pendingVideoState) {
          const st = pendingVideoState;
          pendingVideoState = null;
          applyYouTubeState(st, true);
        } else if (currentVideoState.videoId) {
          applyYouTubeState(currentVideoState, true);
          scheduleYouTubeQualityLock(currentVideoState.videoId);
        }
      },
      onStateChange: (evt) => {
        if (isDisposed) return;
        const st = Number(evt ? evt.data : -99);
        if (st === -1 || st === 1 || st === 3 || st === 5) {
          applyPreferredYouTubeQuality();
        }
      },
      onPlaybackQualityChange: (evt) => {
        if (isDisposed || !ytReady || !ytPlayer) return;
        try {
          const levels = typeof ytPlayer.getAvailableQualityLevels === 'function'
            ? ytPlayer.getAvailableQualityLevels()
            : [];
          if (!Array.isArray(levels) || levels.length === 0) return;
          const targetQuality = chooseBestYouTubeQuality(levels);
          const actual = evt && evt.data ? String(evt.data) : '';
          if (actual !== targetQuality && ytQualityRetryCount < 3) {
            ytQualityRetryCount += 1;
            applyPreferredYouTubeQuality();
          }
        } catch {}
      },
      onError: (evt) => {
        const msg = friendlyYouTubeError(evt ? evt.data : -1);
        showStatusPill(msg, 4600);
        postToFlutter({ type: 'video_error', message: msg });
      },
    },
  });
}

window.onYouTubeIframeAPIReady = initYouTubePlayer;
if (window.YT && window.YT.Player) {
  initYouTubePlayer();
}

// Local player & remote avatars state
const localPlayer = {
  uid: '',
  displayName: 'Sen',
  characterKey: 'human_1',
  x: (Math.random() - 0.5) * 1.4,
  z: 5.8,
  vx: 0,
  vz: 0,
  rotY: Math.PI,
  animState: 'idle',
  seatIndex: null,
};
camera.position.set(localPlayer.x, 1.62, localPlayer.z);

const avatars = new Map();
let speakingUids = new Set();

function normalizeAvatarPayload(item) {
  if (item && item.useSeatAnchor && typeof item.seatIndex === 'number') {
    const seat = room.seats[item.seatIndex];
    if (seat) {
      return {
        ...item,
        x: seat.sitX,
        z: seat.sitZ,
        vx: 0,
        vz: 0,
        rotY: seat.rotY,
        animState: 'sit',
      };
    }
  }
  return item;
}

function syncAvatarsMap(avatarList) {
  const seen = new Set();
  for (const rawItem of avatarList || []) {
    const item = normalizeAvatarPayload(rawItem);
    if (!item || !item.uid || item.uid === localPlayer.uid) continue;
    seen.add(item.uid);
    let inst = avatars.get(item.uid);
    if (!inst) {
      inst = new SalonAvatarInstance({
        uid: item.uid,
        displayName: item.displayName,
        characterKey: item.characterKey,
        isLocal: false,
      });
      inst.setState(item);
      inst.snapToTarget();
      scene.add(inst.root);
      avatars.set(item.uid, inst);
    } else {
      inst.setState(item);
    }
    inst.isSpeaking = speakingUids.has(item.uid);
  }
  for (const [uid, inst] of avatars.entries()) {
    if (!seen.has(uid)) {
      scene.remove(inst.root);
      inst.dispose();
      avatars.delete(uid);
    }
  }
}

// Raycaster & contextual interaction
const raycaster = new THREE.Raycaster();
const centerNdc = new THREE.Vector2(0, 0);
const camForwardVec = new THREE.Vector3();
const toScreenVec = new THREE.Vector3();
let currentTarget = null;

function handlePrimaryInteraction() {
  if (!currentTarget || isHudHidden || isFocusMode) return;
  if (currentTarget.kind === 'seat') {
    const seat = room.seats[currentTarget.seatIndex];
    if (!seat) return;
    if (localPlayer.seatIndex === seat.index) {
      postToFlutter({ type: 'stand_seat', seatIndex: seat.index });
    } else if (seat.ownerUid) {
      showStatusPill('Bu koltuk şu an dolu.');
    } else {
      postToFlutter({ type: 'claim_seat', seatIndex: seat.index });
    }
  } else if (currentTarget.kind === 'screen') {
    controls.exitPointerLockIfNeeded();
    postToFlutter({ type: 'open_screen_controls' });
  } else if (currentTarget.kind === 'light_switch') {
    controls.exitPointerLockIfNeeded();
    postToFlutter({ type: 'open_light_controls' });
  }
}

function handleDoubleTap() {
  if (isHudHidden && !isFocusMode) {
    window.enanoSalon.setHudHidden(false);
    postToFlutter({ type: 'hud_show_requested' });
  }
}

const controls = createSalonControls({
  lookSurface,
  joystickZone,
  joystickKnob,
  onInteract: handlePrimaryInteraction,
  onDoubleTap: handleDoubleTap,
});

contextBtn.addEventListener('click', (e) => {
  e.preventDefault();
  e.stopPropagation();
  handlePrimaryInteraction();
});

standBtn.addEventListener('click', (e) => {
  e.preventDefault();
  e.stopPropagation();
  if (localPlayer.seatIndex !== null) {
    postToFlutter({ type: 'stand_seat', seatIndex: localPlayer.seatIndex });
  }
});

function applySeatAssignment(seatIndex) {
  if (seatIndex === null || seatIndex === undefined || seatIndex < 0 || seatIndex >= room.seats.length) {
    if (localPlayer.seatIndex !== null) {
      const prev = room.seats[localPlayer.seatIndex];
      if (prev) {
        const exitPos = room.clampPlayerPosition(prev.posX, prev.posZ + 1.12);
        localPlayer.x = exitPos.x;
        localPlayer.z = exitPos.z;
      }
    }
    localPlayer.seatIndex = null;
    localPlayer.animState = 'idle';
    standBtn.classList.remove('visible');
    return;
  }

  const seat = room.seats[seatIndex];
  if (!seat) return;
  localPlayer.seatIndex = seat.index;
  localPlayer.x = seat.sitX;
  localPlayer.z = seat.sitZ;
  localPlayer.rotY = seat.rotY;
  localPlayer.animState = 'sit';
  controls.yaw = 0;
  controls.pitch = 0.04;
  standBtn.classList.add('visible');
}

function clearTargetUi() {
  currentTarget = null;
  room.setTargetedSeat(-1);
  room.setTargetedSwitch(false);
  crosshairEl.classList.remove('active');
  targetHintEl.classList.remove('visible');
  contextBtn.classList.remove('visible');
}

// Public bridge API called by Flutter
window.enanoSalon = {
  initSelf(payload) {
    if (!payload) return;
    if (payload.uid) localPlayer.uid = payload.uid;
    if (payload.displayName) localPlayer.displayName = payload.displayName;
    if (payload.characterKey) localPlayer.characterKey = payload.characterKey;
  },
  updateRoomState(payload) {
    if (!payload) return;
    if (payload.seatOwners) {
      room.setSeatOwners(payload.seatOwners);
      let mySeat = null;
      for (const [k, v] of Object.entries(payload.seatOwners)) {
        if (v === localPlayer.uid) {
          mySeat = Number(k);
          break;
        }
      }
      if (mySeat !== localPlayer.seatIndex) {
        applySeatAssignment(mySeat);
      }
    }
    if (payload.lighting) {
      room.setLighting(payload.lighting, { hemiLight, overheadLight });
    }
    if (payload.video) {
      applyYouTubeState(payload.video);
    }
  },
  updateAvatars(avatarList) {
    syncAvatarsMap(avatarList);
  },
  updateSpeakingUids(uids) {
    speakingUids = new Set(Array.isArray(uids) ? uids : []);
    for (const [uid, inst] of avatars.entries()) {
      inst.isSpeaking = speakingUids.has(uid);
    }
  },
  showNotice(text) {
    showStatusPill(text);
  },
  setServerTimeOffset(offsetMs) {
    serverClockOffsetMs = Number(offsetMs || 0);
  },
  setMuted(muted) {
    isLocalMuted = Boolean(muted);
    applyLocalMuteState();
  },
  setFocusMode(enabled) {
    const next = Boolean(enabled);
    if (next === isFocusMode) return;
    isFocusMode = next;
    document.body.classList.toggle('focus-mode', isFocusMode);
    if (isFocusMode) {
      clearTargetUi();
      if (localPlayer.animState === 'walk') {
        localPlayer.animState = 'idle';
        maybeEmitLocalTransform(performance.now());
      }
      preFocusCamera = {
        x: camera.position.x,
        y: camera.position.y,
        z: camera.position.z,
        yaw: controls.yaw,
        pitch: controls.pitch,
      };
      controls.exitPointerLockIfNeeded();
    } else {
      controls.yaw = preFocusCamera.yaw;
      controls.pitch = preFocusCamera.pitch;
    }
  },
  setHudHidden(enabled) {
    const next = Boolean(enabled);
    if (next === isHudHidden) return;
    isHudHidden = next;
    document.body.classList.toggle('hud-hidden', isHudHidden);
    if (isHudHidden) {
      clearTargetUi();
      controls.exitPointerLockIfNeeded();
      showStatusPill('HUD gizlendi • Geri açmak için çift dokun', 2200);
    } else {
      statusPillEl.classList.remove('visible');
    }
  },
  setAppPaused(paused) {
    isAppPaused = Boolean(paused);
    if (isAppPaused) {
      if (ytReady && ytPlayer && typeof ytPlayer.pauseVideo === 'function') {
        try {
          ytPlayer.pauseVideo();
        } catch {}
      }
    } else {
      clock.getDelta();
      if (currentVideoState.videoId) {
        applyYouTubeState(currentVideoState, true);
      }
    }
  },
  seekTo(seconds) {
    if (ytReady && ytPlayer && typeof ytPlayer.seekTo === 'function') {
      try {
        ytPlayer.seekTo(Math.max(0, Number(seconds || 0)), true);
      } catch {}
    }
  },
  dispose() {
    if (isDisposed) return;
    isDisposed = true;
    clearQualityTimers();
    if (rafId) {
      cancelAnimationFrame(rafId);
      rafId = 0;
    }
    window.removeEventListener('resize', handleViewportResize);
    if (resizeObserver) {
      resizeObserver.disconnect();
      resizeObserver = null;
    }
    for (const inst of avatars.values()) {
      scene.remove(inst.root);
      inst.dispose();
    }
    avatars.clear();
    const disposedGeos = new Set();
    const disposedMats = new Set();
    const disposedTexs = new Set();
    scene.traverse((obj) => {
      if (obj.geometry && !disposedGeos.has(obj.geometry)) {
        disposedGeos.add(obj.geometry);
        obj.geometry.dispose();
      }
      if (obj.material) {
        const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
        for (const m of mats) {
          if (!m || disposedMats.has(m)) continue;
          disposedMats.add(m);
          if (m.map && !disposedTexs.has(m.map)) {
            disposedTexs.add(m.map);
            m.map.dispose();
          }
          m.dispose();
        }
      }
    });
    if (ytPlayer && typeof ytPlayer.destroy === 'function') {
      try {
        ytPlayer.destroy();
      } catch {}
    }
    renderer.dispose();
  },
};

function updateCrosshairTarget() {
  raycaster.setFromCamera(centerNdc, camera);
  const hits = raycaster.intersectObjects(room.interactables, false);
  let nextTarget = null;

  for (const hit of hits) {
    const data = hit.object.userData || {};
    if (data.kind === 'seat') {
      if (localPlayer.seatIndex === data.seatIndex) continue;
      if (hit.distance <= 4.6) {
        nextTarget = { kind: 'seat', seatIndex: data.seatIndex, distance: hit.distance };
      }
      break;
    }
    if (data.kind === 'light_switch') {
      if (hit.distance <= 4.2) {
        nextTarget = { kind: 'light_switch', distance: hit.distance };
      }
      break;
    }
    if (data.kind === 'screen') {
      if (hit.distance <= 17.5) {
        nextTarget = { kind: 'screen', distance: hit.distance };
      }
      break;
    }
  }

  currentTarget = nextTarget;
  room.setTargetedSeat(
    nextTarget && nextTarget.kind === 'seat' && !room.seats[nextTarget.seatIndex]?.ownerUid
      ? nextTarget.seatIndex
      : -1,
  );
  room.setTargetedSwitch(Boolean(nextTarget && nextTarget.kind === 'light_switch'));

  if (!nextTarget) {
    crosshairEl.classList.remove('active');
    targetHintEl.classList.remove('visible');
    contextBtn.classList.remove('visible');
    return;
  }

  crosshairEl.classList.add('active');
  if (nextTarget.kind === 'seat') {
    const seat = room.seats[nextTarget.seatIndex];
    const seatNum = nextTarget.seatIndex + 1;
    if (localPlayer.seatIndex === nextTarget.seatIndex) {
      targetHintEl.textContent = `Koltuk ${seatNum} (Sen)`;
      contextBtn.textContent = 'Kalk';
    } else if (seat && seat.ownerUid) {
      targetHintEl.textContent = `Koltuk ${seatNum} • Dolu`;
      contextBtn.textContent = 'Dolu';
    } else {
      targetHintEl.textContent = `Koltuk ${seatNum}`;
      contextBtn.textContent = 'Otur';
    }
    targetHintEl.classList.add('visible');
    contextBtn.classList.add('visible');
  } else if (nextTarget.kind === 'light_switch') {
    targetHintEl.textContent = 'Işık Şalteri';
    contextBtn.textContent = 'Ayarla';
    targetHintEl.classList.add('visible');
    contextBtn.classList.add('visible');
  } else {
    targetHintEl.textContent = 'Sinema Perdesi';
    contextBtn.textContent = 'Video';
    targetHintEl.classList.add('visible');
    contextBtn.classList.add('visible');
  }
}

// Network throttle (~20 Hz max while moving, immediate send on stop/state change)
let lastSentAtMs = 0;
let localTransformSeq = 0;
let lastSentState = { x: 999, z: 999, rotY: 999, animState: '', seatIndex: -1 };

function maybeEmitLocalTransform(nowMs) {
  if (!localPlayer.uid) return;
  const animOrSeatChanged =
    localPlayer.animState !== lastSentState.animState ||
    localPlayer.seatIndex !== lastSentState.seatIndex;
  const stoppingNow =
    lastSentState.animState === 'walk' && localPlayer.animState !== 'walk';
  const minIntervalMs = stoppingNow ? 0 : (animOrSeatChanged ? 25 : 50);
  if (nowMs - lastSentAtMs < minIntervalMs) return;

  const dx = Math.abs(localPlayer.x - lastSentState.x);
  const dz = Math.abs(localPlayer.z - lastSentState.z);
  const dr = Math.abs(localPlayer.rotY - lastSentState.rotY);
  const changed =
    animOrSeatChanged ||
    dx > 0.015 ||
    dz > 0.015 ||
    dr > 0.035;

  if (!changed) return;

  lastSentAtMs = nowMs;
  localTransformSeq += 1;
  const isWalking = localPlayer.animState === 'walk';
  const sendVx = isWalking ? Number(localPlayer.vx.toFixed(3)) : 0;
  const sendVz = isWalking ? Number(localPlayer.vz.toFixed(3)) : 0;
  lastSentState = {
    x: localPlayer.x,
    z: localPlayer.z,
    rotY: localPlayer.rotY,
    animState: localPlayer.animState,
    seatIndex: localPlayer.seatIndex,
  };

  postToFlutter({
    type: 'avatar_state',
    seq: localTransformSeq,
    x: Number(localPlayer.x.toFixed(3)),
    z: Number(localPlayer.z.toFixed(3)),
    vx: sendVx,
    vz: sendVz,
    rotY: Number(localPlayer.rotY.toFixed(3)),
    animState: localPlayer.animState,
    seatIndex: localPlayer.seatIndex,
  });
}

let viewportWidth = Math.max(1, window.innerWidth || 1);
let viewportHeight = Math.max(1, window.innerHeight || 1);

function handleViewportResize() {
  viewportWidth = Math.max(1, window.innerWidth || document.documentElement.clientWidth || 1);
  viewportHeight = Math.max(1, window.innerHeight || document.documentElement.clientHeight || 1);
  camera.aspect = viewportWidth / viewportHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(viewportWidth, viewportHeight);
  cssRenderer.setSize(viewportWidth, viewportHeight);
  lastCssSignature = '';
}

window.addEventListener('resize', handleViewportResize);
if (typeof ResizeObserver !== 'undefined') {
  const rootEl = document.getElementById('scene-root');
  if (rootEl) {
    resizeObserver = new ResizeObserver(handleViewportResize);
    resizeObserver.observe(rootEl);
  }
}

const clock = new THREE.Clock();
let headBobPhase = 0;
let lastRayAtMs = 0;
let lastProgressAtMs = 0;
let lastRenderAtMs = 0;
let avgFrameWorkMs = 8;
let thermalCapActive = false;

function computeFocusCameraPose() {
  const aspect = Math.max(1.0, camera.aspect || 1.77);
  const vFovRad = THREE.MathUtils.degToRad(camera.fov);
  const hFovRad = 2 * Math.atan(Math.tan(vFovRad / 2) * aspect);
  const distH = 6.7 / Math.tan(hFovRad / 2);
  const distV = 2.85 / Math.tan(vFovRad / 2);
  const dist = Math.max(distH, distV);
  return {
    x: 0,
    y: room.screenCenter.y,
    z: room.screenCenter.z + dist,
  };
}

function animate() {
  if (isDisposed) return;
  rafId = requestAnimationFrame(animate);
  if (isAppPaused) return;

  const nowMs = performance.now();
  // Keep real GPUs uncapped for smooth 60 FPS even on 2 GB RAM tablets; only cap software GL.
  const hasVideo = currentVideoState.videoId.length > 0;
  const minFrameMs = softGl ? 24 : 0;
  if (minFrameMs > 0 && nowMs - lastRenderAtMs < minFrameMs) {
    return;
  }
  lastRenderAtMs = nowMs;
  const frameWorkStart = nowMs;

  const dt = Math.min(clock.getDelta(), 0.05);
  const elapsed = clock.elapsedTime;

  if (isFocusMode) {
    const targetPose = computeFocusCameraPose();
    camera.position.x = THREE.MathUtils.damp(camera.position.x, targetPose.x, 8, dt);
    camera.position.y = THREE.MathUtils.damp(camera.position.y, targetPose.y, 8, dt);
    camera.position.z = THREE.MathUtils.damp(camera.position.z, targetPose.z, 8, dt);
    camera.rotation.y = THREE.MathUtils.damp(camera.rotation.y, 0, 8, dt);
    camera.rotation.x = THREE.MathUtils.damp(camera.rotation.x, 0, 8, dt);
  } else if (localPlayer.seatIndex !== null) {
    const seat = room.seats[localPlayer.seatIndex];
    if (seat) {
      camera.position.x = THREE.MathUtils.damp(camera.position.x, seat.eyeX, 12, dt);
      camera.position.y = THREE.MathUtils.damp(camera.position.y, seat.eyeY, 12, dt);
      camera.position.z = THREE.MathUtils.damp(camera.position.z, seat.eyeZ, 12, dt);
      localPlayer.x = seat.sitX;
      localPlayer.z = seat.sitZ;
      localPlayer.vx = 0;
      localPlayer.vz = 0;
      localPlayer.rotY = seat.rotY;
      localPlayer.animState = 'sit';
    }
    camera.rotation.y = controls.yaw;
    camera.rotation.x = controls.pitch;
  } else {
    const move = controls.getMoveInput();
    const speed = 3.65;
    if (Math.abs(move.x) > 0.01 || Math.abs(move.y) > 0.01) {
      const yaw = controls.yaw;
      const forwardX = -Math.sin(yaw);
      const forwardZ = -Math.cos(yaw);
      const rightX = Math.cos(yaw);
      const rightZ = -Math.sin(yaw);

      const prevX = localPlayer.x;
      const prevZ = localPlayer.z;
      const nextX = prevX + (rightX * move.x + forwardX * move.y) * speed * dt;
      const nextZ = prevZ + (rightZ * move.x + forwardZ * move.y) * speed * dt;
      const clamped = room.clampPlayerPosition(nextX, nextZ);
      localPlayer.x = clamped.x;
      localPlayer.z = clamped.z;
      if (dt > 0.0001) {
        localPlayer.vx = (clamped.x - prevX) / dt;
        localPlayer.vz = (clamped.z - prevZ) / dt;
      }
      localPlayer.animState = 'walk';
      headBobPhase += dt * 9.5;
    } else {
      localPlayer.vx = 0;
      localPlayer.vz = 0;
      localPlayer.animState = 'idle';
    }
    localPlayer.rotY = controls.yaw + Math.PI;
    const targetEyeY = localPlayer.animState === 'walk'
      ? 1.62 + Math.abs(Math.sin(headBobPhase)) * 0.035
      : 1.62;
    camera.position.x = THREE.MathUtils.damp(camera.position.x, localPlayer.x, 16, dt);
    camera.position.y = THREE.MathUtils.damp(camera.position.y, targetEyeY, 12, dt);
    camera.position.z = THREE.MathUtils.damp(camera.position.z, localPlayer.z, 16, dt);
    camera.rotation.y = controls.yaw;
    camera.rotation.x = controls.pitch;
  }

  for (const inst of avatars.values()) {
    inst.update(dt, elapsed);
  }

  if (!isFocusMode && !isHudHidden && nowMs - lastRayAtMs >= 120) {
    lastRayAtMs = nowMs;
    updateCrosshairTarget();
  }

  if (!isFocusMode) {
    maybeEmitLocalTransform(nowMs);
  }

  if (ytReady && ytPlayer && hasVideo && nowMs - lastProgressAtMs >= 1000) {
    lastProgressAtMs = nowMs;
    try {
      const pos = Number(ytPlayer.getCurrentTime ? ytPlayer.getCurrentTime() : 0);
      const dur = Number(ytPlayer.getDuration ? ytPlayer.getDuration() : 0);
      postToFlutter({
        type: 'video_progress',
        positionSec: Number.isFinite(pos) ? pos : 0,
        durationSec: Number.isFinite(dur) ? dur : 0,
      });
    } catch {}
  }

  // Prevent CSS3D behind-camera projection inversion AND only re-render DOM transform
  // when camera pose / visibility / viewport actually changed.
  camera.getWorldDirection(camForwardVec);
  toScreenVec.copy(room.screenCenter).sub(camera.position).normalize();
  const screenVisible = hasVideo && camForwardVec.dot(toScreenVec) > 0.12;
  if (cssScreenObject.visible !== screenVisible) {
    cssScreenObject.visible = screenVisible;
    ytShell.style.opacity = screenVisible ? '1' : '0';
    ytShell.style.visibility = screenVisible ? 'visible' : 'hidden';
    lastCssSignature = '';
  }

  renderer.render(scene, camera);

  if (screenVisible) {
    const cssSig = `${viewportWidth}x${viewportHeight}|${camera.position.x.toFixed(3)},${camera.position.y.toFixed(3)},${camera.position.z.toFixed(3)}|${camera.rotation.x.toFixed(4)},${camera.rotation.y.toFixed(4)}`;
    if (cssSig !== lastCssSignature) {
      lastCssSignature = cssSig;
      cssRenderer.render(cssScene, camera);
    }
  }

  const workMs = performance.now() - frameWorkStart;
  avgFrameWorkMs = avgFrameWorkMs * 0.92 + workMs * 0.08;
  if (!thermalCapActive && avgFrameWorkMs > 20.5) {
    thermalCapActive = true;
    renderer.setPixelRatio(Math.min(targetPixelRatio, 0.72));
  } else if (thermalCapActive && avgFrameWorkMs < 12.5) {
    thermalCapActive = false;
    renderer.setPixelRatio(targetPixelRatio);
  }
}

window.__enanoSceneReady = true;
handleViewportResize();
postToFlutter({ type: 'scene_ready' });
animate();
