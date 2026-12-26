import * as THREE from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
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

function showStatusPill(text, durationMs = 2800) {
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

// Detect software WebGL vs hardware GPU for crisp mobile 60 FPS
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
const scene = new THREE.Scene();
scene.background = new THREE.Color(0x070916);
scene.fog = new THREE.FogExp2(0x070916, 0.018);

const camera = new THREE.PerspectiveCamera(
  60,
  window.innerWidth / window.innerHeight,
  0.1,
  45,
);
camera.rotation.order = 'YXZ';

const renderer = new THREE.WebGLRenderer({
  antialias: !softGl,
  powerPreference: 'high-performance',
});
renderer.setPixelRatio(softGl ? 1 : Math.min(window.devicePixelRatio || 1, 1.75));
renderer.setSize(window.innerWidth, window.innerHeight);
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.05;
renderer.shadowMap.enabled = !softGl;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
webglLayer.appendChild(renderer.domElement);

// PMREM Environment lighting for sleek metallic/glossy cinema surfaces
if (!softGl) {
  try {
    const pmrem = new THREE.PMREMGenerator(renderer);
    scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
    scene.environmentIntensity = 0.52;
    pmrem.dispose();
  } catch {}
}

// Base illumination: soft purple/indigo ambient + directional overhead cinema light
const hemiLight = new THREE.HemisphereLight(0x6e85ff, 0x17142e, 0.72);
scene.add(hemiLight);

const overheadLight = new THREE.DirectionalLight(0xb8c6ff, 0.95);
overheadLight.position.set(1.5, 6.0, 2.5);
if (!softGl) {
  overheadLight.castShadow = true;
  overheadLight.shadow.mapSize.set(1024, 1024);
  overheadLight.shadow.camera.near = 0.5;
  overheadLight.shadow.camera.far = 20;
  overheadLight.shadow.camera.left = -8;
  overheadLight.shadow.camera.right = 8;
  overheadLight.shadow.camera.top = 9;
  overheadLight.shadow.camera.bottom = -9;
}
scene.add(overheadLight);

// CSS3D renderer mounted in sync for YouTube player on front cinema wall
const cssScene = new THREE.Scene();
const cssRenderer = new CSS3DRenderer();
cssRenderer.setSize(window.innerWidth, window.innerHeight);
css3dLayer.appendChild(cssRenderer.domElement);

const room = buildCinemaRoom(scene);
const cssScreenObject = new CSS3DObject(ytShell);
cssScreenObject.position.copy(room.screenCenter);
cssScreenObject.scale.set(0.01, 0.01, 0.01); // 1280px -> 12.8m, 520px -> 5.2m
cssScene.add(cssScreenObject);

// YouTube IFrame Player API integration
let ytPlayer = null;
let ytReady = false;
let serverClockOffsetMs = 0;
let isLocalMuted = false;
let isAppPaused = false;
let isFocusMode = false;
let preFocusCamera = { x: 0, y: 1.62, z: 5.8, yaw: 0, pitch: -0.04 };
let currentVideoState = {
  videoId: '',
  isPlaying: false,
  positionSec: 0,
  updatedAtMs: 0,
};
let pendingVideoState = null;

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

function applyYouTubeState(state) {
  currentVideoState = {
    videoId: (state && state.videoId) || '',
    isPlaying: Boolean(state && state.isPlaying),
    positionSec: Number((state && state.positionSec) || 0),
    updatedAtMs: Number((state && state.updatedAtMs) || serverNowMs()),
  };
  const hasVideo = currentVideoState.videoId.length > 0;
  room.setScreenActive(hasVideo, hasVideo ? null : 'Salon sahibi henüz bir video açmadı');

  if (!hasVideo) {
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

  let desiredPos = Math.max(0, currentVideoState.positionSec);
  if (currentVideoState.isPlaying && currentVideoState.updatedAtMs > 0) {
    desiredPos += Math.max(0, (serverNowMs() - currentVideoState.updatedAtMs) / 1000);
  }

  const loadedData = typeof ytPlayer.getVideoData === 'function' ? ytPlayer.getVideoData() : null;
  const loadedId = (loadedData && loadedData.video_id) || '';

  if (loadedId !== currentVideoState.videoId) {
    if (currentVideoState.isPlaying && !isAppPaused) {
      ytPlayer.loadVideoById({ videoId: currentVideoState.videoId, startSeconds: desiredPos });
    } else {
      ytPlayer.cueVideoById({ videoId: currentVideoState.videoId, startSeconds: desiredPos });
    }
    applyLocalMuteState();
    return;
  }

  if (typeof ytPlayer.getCurrentTime === 'function') {
    const currentPos = Number(ytPlayer.getCurrentTime() || 0);
    if (Math.abs(currentPos - desiredPos) > 1.5) {
      ytPlayer.seekTo(desiredPos, true);
    }
  }

  applyLocalMuteState();
  if (currentVideoState.isPlaying && !isAppPaused) {
    ytPlayer.playVideo();
  } else {
    ytPlayer.pauseVideo();
  }
}

function initYouTubePlayer() {
  if (ytPlayer || !window.YT || !window.YT.Player) return;
  ytPlayer = new window.YT.Player('yt-player-frame', {
    width: '1280',
    height: '520',
    videoId: currentVideoState.videoId || '',
    playerVars: {
      autoplay: 0,
      controls: 0,
      disablekb: 1,
      fs: 0,
      modestbranding: 1,
      rel: 0,
      playsinline: 1,
      origin: window.location.origin,
    },
    events: {
      onReady: () => {
        ytReady = true;
        applyLocalMuteState();
        if (pendingVideoState) {
          const st = pendingVideoState;
          pendingVideoState = null;
          applyYouTubeState(st);
        } else if (currentVideoState.videoId) {
          applyYouTubeState(currentVideoState);
        }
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
  if (!currentTarget) return;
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
  }
}

const controls = createSalonControls({
  lookSurface,
  joystickZone,
  joystickKnob,
  onInteract: handlePrimaryInteraction,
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
        // Step smoothly forward into aisle when standing up
        localPlayer.x = prev.posX;
        localPlayer.z = prev.posZ + 0.92;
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
  // Turn camera softly toward cinema screen when sitting down
  controls.yaw = 0;
  controls.pitch = 0.04;
  standBtn.classList.add('visible');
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
  setAppPaused(paused) {
    isAppPaused = Boolean(paused);
    if (isAppPaused) {
      if (ytReady && ytPlayer && typeof ytPlayer.pauseVideo === 'function') {
        try {
          ytPlayer.pauseVideo();
        } catch {}
      }
    } else {
      clock.getDelta(); // prevent huge dt jump on resume
      if (currentVideoState.videoId) {
        applyYouTubeState(currentVideoState);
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
  } else {
    targetHintEl.textContent = 'Sinema Perdesi';
    contextBtn.textContent = 'Video';
    targetHintEl.classList.add('visible');
    contextBtn.classList.add('visible');
  }
}

// Network throttle (~8 Hz max, only on meaningful delta)
let lastSentAtMs = 0;
let lastSentState = { x: 999, z: 999, rotY: 999, animState: '', seatIndex: -1 };

function maybeEmitLocalTransform(nowMs) {
  if (!localPlayer.uid || nowMs - lastSentAtMs < 125) return;
  const dx = Math.abs(localPlayer.x - lastSentState.x);
  const dz = Math.abs(localPlayer.z - lastSentState.z);
  const dr = Math.abs(localPlayer.rotY - lastSentState.rotY);
  const changed =
    dx > 0.04 ||
    dz > 0.04 ||
    dr > 0.07 ||
    localPlayer.animState !== lastSentState.animState ||
    localPlayer.seatIndex !== lastSentState.seatIndex;

  if (!changed) return;

  lastSentAtMs = nowMs;
  lastSentState = {
    x: localPlayer.x,
    z: localPlayer.z,
    rotY: localPlayer.rotY,
    animState: localPlayer.animState,
    seatIndex: localPlayer.seatIndex,
  };

  postToFlutter({
    type: 'avatar_state',
    x: Number(localPlayer.x.toFixed(3)),
    z: Number(localPlayer.z.toFixed(3)),
    rotY: Number(localPlayer.rotY.toFixed(3)),
    animState: localPlayer.animState,
    seatIndex: localPlayer.seatIndex,
  });
}

function handleViewportResize() {
  const w = Math.max(1, window.innerWidth || document.documentElement.clientWidth || 1);
  const h = Math.max(1, window.innerHeight || document.documentElement.clientHeight || 1);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
  renderer.setSize(w, h);
  cssRenderer.setSize(w, h);
}

window.addEventListener('resize', handleViewportResize);
if (typeof ResizeObserver !== 'undefined') {
  const rootEl = document.getElementById('scene-root');
  if (rootEl) {
    new ResizeObserver(handleViewportResize).observe(rootEl);
  }
}

const clock = new THREE.Clock();
let headBobPhase = 0;
let lastRayAtMs = 0;
let lastProgressAtMs = 0;

function computeFocusCameraPose() {
  const aspect = Math.max(1.0, camera.aspect || 1.77);
  const vFovRad = THREE.MathUtils.degToRad(camera.fov);
  const hFovRad = 2 * Math.atan(Math.tan(vFovRad / 2) * aspect);
  // Fit 12.8m x 5.2m screen snugly inside landscape viewport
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
  requestAnimationFrame(animate);
  if (isAppPaused) return;

  const dt = Math.min(clock.getDelta(), 0.05);
  const elapsed = clock.elapsedTime;
  const nowMs = performance.now();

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

      const nextX = localPlayer.x + (rightX * move.x + forwardX * move.y) * speed * dt;
      const nextZ = localPlayer.z + (rightZ * move.x + forwardZ * move.y) * speed * dt;
      const clamped = room.clampPlayerPosition(nextX, nextZ);
      localPlayer.x = clamped.x;
      localPlayer.z = clamped.z;
      localPlayer.animState = 'walk';
      headBobPhase += dt * 9.5;
    } else {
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

  if (!isFocusMode && nowMs - lastRayAtMs >= 50) {
    lastRayAtMs = nowMs;
    updateCrosshairTarget();
  }

  if (!isFocusMode) {
    maybeEmitLocalTransform(nowMs);
  }

  if (ytReady && ytPlayer && currentVideoState.videoId && nowMs - lastProgressAtMs >= 1000) {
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

  // Prevent CSS3D behind-camera projection inversion when looking away from screen
  camera.getWorldDirection(camForwardVec);
  toScreenVec.copy(room.screenCenter).sub(camera.position).normalize();
  const screenVisible = currentVideoState.videoId.length > 0 && camForwardVec.dot(toScreenVec) > 0.12;
  cssScreenObject.visible = screenVisible;
  ytShell.style.opacity = screenVisible ? '1' : '0';
  ytShell.style.visibility = screenVisible ? 'visible' : 'hidden';

  renderer.render(scene, camera);
  cssRenderer.render(cssScene, camera);
}

// Signal Flutter that Three.js scene is initialized and ready for payloads
window.__enanoSceneReady = true;
handleViewportResize();
postToFlutter({ type: 'scene_ready' });
animate();
