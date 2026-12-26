import * as THREE from 'three';

export function createSalonControls({
  lookSurface,
  joystickZone,
  joystickKnob,
  onInteract,
  onDoubleTap,
}) {
  const state = {
    yaw: 0,
    pitch: -0.04,
    joyX: 0,
    joyY: 0,
    keys: new Set(),
    pointerLocked: false,
  };

  let joyPointerId = null;
  let lookPointerId = null;
  let lastLookX = 0;
  let lastLookY = 0;
  let joyCenterX = 0;
  let joyCenterY = 0;
  const maxRadius = 36;
  const deadzone = 0.14;

  // Quick double-tap tracking (used to exit HUD-hide mode seamlessly)
  let tapStartX = 0;
  let tapStartY = 0;
  let tapStartTime = 0;
  let tapMoved = false;
  let lastTapTime = 0;
  let lastTapX = 0;
  let lastTapY = 0;

  function beginTapCandidate(clientX, clientY) {
    tapStartX = clientX;
    tapStartY = clientY;
    tapStartTime = performance.now();
    tapMoved = false;
  }

  function trackTapMovement(clientX, clientY) {
    if (!tapMoved && Math.hypot(clientX - tapStartX, clientY - tapStartY) > 14) {
      tapMoved = true;
    }
  }

  function finishTapCandidate(clientX, clientY) {
    const now = performance.now();
    if (!tapMoved && now - tapStartTime < 260) {
      if (
        lastTapTime > 0 &&
        now - lastTapTime < 340 &&
        Math.hypot(clientX - lastTapX, clientY - lastTapY) < 48
      ) {
        lastTapTime = 0;
        if (onDoubleTap) onDoubleTap();
        return;
      }
      lastTapTime = now;
      lastTapX = clientX;
      lastTapY = clientY;
    }
  }

  function updateJoystickVisual(nx, ny) {
    const px = nx * maxRadius;
    const py = -ny * maxRadius;
    joystickKnob.style.transform = `translate3d(${px.toFixed(1)}px, ${py.toFixed(1)}px, 0)`;
  }

  function resetJoystick() {
    joyPointerId = null;
    state.joyX = 0;
    state.joyY = 0;
    updateJoystickVisual(0, 0);
  }

  function handleJoystickMove(clientX, clientY) {
    const dx = clientX - joyCenterX;
    const dy = clientY - joyCenterY;
    const dist = Math.hypot(dx, dy);
    const clamped = Math.min(dist, maxRadius);
    const norm = dist > 0.001 ? clamped / maxRadius : 0;

    if (norm < deadzone) {
      state.joyX = 0;
      state.joyY = 0;
      updateJoystickVisual(0, 0);
      return;
    }

    const scaled = (norm - deadzone) / (1 - deadzone);
    const ux = dx / dist;
    const uy = dy / dist;
    state.joyX = ux * scaled;
    state.joyY = -uy * scaled;
    updateJoystickVisual(ux * norm, -uy * norm);
  }

  joystickZone.addEventListener('pointerdown', (e) => {
    e.preventDefault();
    e.stopPropagation();
    const rect = joystickZone.getBoundingClientRect();
    joyCenterX = rect.left + rect.width / 2;
    joyCenterY = rect.top + rect.height / 2;
    joyPointerId = e.pointerId;
    beginTapCandidate(e.clientX, e.clientY);
    try {
      joystickZone.setPointerCapture(e.pointerId);
    } catch {}
    handleJoystickMove(e.clientX, e.clientY);
  });

  joystickZone.addEventListener('pointermove', (e) => {
    if (e.pointerId !== joyPointerId) return;
    e.preventDefault();
    trackTapMovement(e.clientX, e.clientY);
    handleJoystickMove(e.clientX, e.clientY);
  });

  joystickZone.addEventListener('pointerup', (e) => {
    if (e.pointerId === joyPointerId) {
      finishTapCandidate(e.clientX, e.clientY);
      resetJoystick();
    }
  });
  joystickZone.addEventListener('pointercancel', (e) => {
    if (e.pointerId === joyPointerId) resetJoystick();
  });

  // Drag anywhere outside HUD controls for camera look
  lookSurface.addEventListener('pointerdown', (e) => {
    if (lookPointerId !== null) return;
    lookPointerId = e.pointerId;
    lastLookX = e.clientX;
    lastLookY = e.clientY;
    beginTapCandidate(e.clientX, e.clientY);
    try {
      lookSurface.setPointerCapture(e.pointerId);
    } catch {}
    // Desktop mouse pointer-lock opt-in when clicking look surface with mouse
    if (e.pointerType === 'mouse' && lookSurface.requestPointerLock && !document.pointerLockElement) {
      try {
        lookSurface.requestPointerLock();
      } catch {}
    }
  });

  lookSurface.addEventListener('pointermove', (e) => {
    if (document.pointerLockElement === lookSurface) {
      state.yaw -= (e.movementX || 0) * 0.0028;
      state.pitch = THREE.MathUtils.clamp(
        state.pitch - (e.movementY || 0) * 0.0024,
        -1.05,
        1.05,
      );
      return;
    }
    if (e.pointerId !== lookPointerId) return;
    trackTapMovement(e.clientX, e.clientY);
    const dx = e.clientX - lastLookX;
    const dy = e.clientY - lastLookY;
    lastLookX = e.clientX;
    lastLookY = e.clientY;
    state.yaw -= dx * 0.0044;
    state.pitch = THREE.MathUtils.clamp(state.pitch - dy * 0.0036, -1.05, 1.05);
  });

  function releaseLook(e) {
    if (e.pointerId === lookPointerId) {
      if (e.type === 'pointerup') {
        finishTapCandidate(e.clientX, e.clientY);
      }
      lookPointerId = null;
    }
  }
  lookSurface.addEventListener('pointerup', releaseLook);
  lookSurface.addEventListener('pointercancel', releaseLook);

  // Desktop mouse move while PointerLock is active
  document.addEventListener('mousemove', (e) => {
    if (document.pointerLockElement === lookSurface) {
      state.yaw -= (e.movementX || 0) * 0.0028;
      state.pitch = THREE.MathUtils.clamp(
        state.pitch - (e.movementY || 0) * 0.0024,
        -1.05,
        1.05,
      );
    }
  });

  document.addEventListener('pointerlockchange', () => {
    state.pointerLocked = document.pointerLockElement === lookSurface;
  });

  window.addEventListener('keydown', (e) => {
    const code = e.code;
    state.keys.add(code);
    if (code === 'KeyE' && onInteract) {
      onInteract();
    } else if (code === 'Escape' && document.pointerLockElement && document.exitPointerLock) {
      try {
        document.exitPointerLock();
      } catch {}
    }
  });

  window.addEventListener('keyup', (e) => {
    state.keys.delete(e.code);
  });

  window.addEventListener('blur', () => {
    state.keys.clear();
    resetJoystick();
  });

  function getMoveInput() {
    let kx = 0;
    let ky = 0;
    if (state.keys.has('KeyW') || state.keys.has('ArrowUp')) ky += 1;
    if (state.keys.has('KeyS') || state.keys.has('ArrowDown')) ky -= 1;
    if (state.keys.has('KeyD') || state.keys.has('ArrowRight')) kx += 1;
    if (state.keys.has('KeyA') || state.keys.has('ArrowLeft')) kx -= 1;

    const len = Math.hypot(kx, ky);
    if (len > 1) {
      kx /= len;
      ky /= len;
    }

    const x = Math.abs(kx) > 0.01 ? kx : state.joyX;
    const y = Math.abs(ky) > 0.01 ? ky : state.joyY;
    return { x, y };
  }

  return {
    get yaw() {
      return state.yaw;
    },
    set yaw(v) {
      state.yaw = v;
    },
    get pitch() {
      return state.pitch;
    },
    set pitch(v) {
      state.pitch = v;
    },
    getMoveInput,
    exitPointerLockIfNeeded() {
      if (document.pointerLockElement && document.exitPointerLock) {
        try {
          document.exitPointerLock();
        } catch {}
      }
    },
  };
}
