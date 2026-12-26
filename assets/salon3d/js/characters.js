import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';

const gltfLoader = new GLTFLoader();
const customGlbCache = new Map();

const HUMAN_PRESETS = Object.freeze({
  human_1: {
    name: 'Atlas',
    skin: 0xf1c2a0,
    hair: 0x1d2236,
    hairStyle: 'swept',
    top: 0x1d2a4e,
    topAccent: 0x55e6e0,
    pants: 0x171c30,
    shoes: 0xe6edf8,
    accessory: 'hoodie_stripe',
    eyeColor: 0x1b2436,
    phaseOffset: 0.0,
  },
  human_2: {
    name: 'Lina',
    skin: 0xe6ad8c,
    hair: 0x4b2b22,
    hairStyle: 'long',
    top: 0x9b2d7a,
    topAccent: 0xff4fcb,
    pants: 0x191d32,
    shoes: 0xff70d4,
    accessory: 'headphones',
    eyeColor: 0x261d24,
    phaseOffset: 0.7,
  },
  human_3: {
    name: 'Ege',
    skin: 0xd1946d,
    hair: 0x241914,
    hairStyle: 'wavy',
    top: 0x222634,
    topAccent: 0xff9f43,
    pants: 0x242a27,
    shoes: 0x2b2d38,
    accessory: 'glasses',
    eyeColor: 0x1c1714,
    phaseOffset: 1.4,
  },
  human_4: {
    name: 'Mira',
    skin: 0xf5ceb8,
    hair: 0x3b1f25,
    hairStyle: 'bun',
    top: 0x226957,
    topAccent: 0x34d399,
    pants: 0x1d2747,
    shoes: 0xeff2f7,
    accessory: 'collar',
    eyeColor: 0x1e2b27,
    phaseOffset: 2.1,
  },
  human_5: {
    name: 'Kaan',
    skin: 0xdba47d,
    hair: 0x7b6a5c,
    hairStyle: 'parted',
    top: 0x1f2544,
    topAccent: 0x8c7dff,
    pants: 0x131626,
    shoes: 0x1e1924,
    accessory: 'trench',
    eyeColor: 0x1f2338,
    phaseOffset: 2.8,
  },
});

export function normalizeHumanKey(key) {
  return Object.prototype.hasOwnProperty.call(HUMAN_PRESETS, key) ? key : 'human_1';
}

function createNameTagSprite(displayName) {
  const label = (displayName || 'Kullanıcı').trim().slice(0, 20);
  const canvas = document.createElement('canvas');
  canvas.width = 320;
  canvas.height = 72;
  const ctx = canvas.getContext('2d');

  ctx.clearRect(0, 0, canvas.width, canvas.height);
  const w = canvas.width - 24;
  const h = 48;
  const x = 12;
  const y = 12;
  const r = 24;

  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + r);
  ctx.lineTo(x + w, y + h - r);
  ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
  ctx.lineTo(x + r, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - r);
  ctx.lineTo(x, y + r);
  ctx.quadraticCurveTo(x, y, x + r, y);
  ctx.closePath();

  ctx.fillStyle = 'rgba(11, 14, 30, 0.84)';
  ctx.fill();
  ctx.lineWidth = 2.5;
  ctx.strokeStyle = 'rgba(85, 230, 224, 0.65)';
  ctx.stroke();

  ctx.fillStyle = '#f4f5ff';
  ctx.font = '700 24px sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(label, canvas.width / 2, y + h / 2 + 1);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  const mat = new THREE.SpriteMaterial({ map: tex, transparent: true, depthTest: false });
  const sprite = new THREE.Sprite(mat);
  sprite.scale.set(1.25, 0.28, 1);
  return sprite;
}

async function tryLoadCustomGlb(characterKey) {
  const safeKey = normalizeHumanKey(characterKey);
  if (customGlbCache.has(safeKey)) {
    return customGlbCache.get(safeKey);
  }
  const url = `./models/${safeKey}.glb`;
  const promise = (async () => {
    try {
      const probe = await fetch(url, { method: 'HEAD' });
      if (!probe.ok) return null;
      return await new Promise((resolve) => {
        gltfLoader.load(
          url,
          (gltf) => resolve(gltf),
          undefined,
          () => resolve(null),
        );
      });
    } catch {
      return null;
    }
  })();
  customGlbCache.set(safeKey, promise);
  return promise;
}

function buildHumanHair(head, preset, hairMat) {
  // Base skull cap
  const crown = new THREE.Mesh(new THREE.BoxGeometry(0.27, 0.08, 0.26), hairMat);
  crown.position.set(0, 0.24, -0.01);
  crown.castShadow = true;
  head.add(crown);

  const backHair = new THREE.Mesh(new THREE.BoxGeometry(0.26, 0.18, 0.06), hairMat);
  backHair.position.set(0, 0.15, -0.12);
  head.add(backHair);

  if (preset.hairStyle === 'swept') {
    const swoop = new THREE.Mesh(new THREE.BoxGeometry(0.22, 0.07, 0.11), hairMat);
    swoop.position.set(0.02, 0.26, 0.09);
    swoop.rotation.z = -0.12;
    head.add(swoop);
  } else if (preset.hairStyle === 'long') {
    const drape = new THREE.Mesh(new THREE.BoxGeometry(0.27, 0.34, 0.08), hairMat);
    drape.position.set(0, 0.02, -0.12);
    head.add(drape);
    for (const side of [-1, 1]) {
      const lock = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.24, 0.07), hairMat);
      lock.position.set(side * 0.12, 0.06, 0.05);
      head.add(lock);
    }
  } else if (preset.hairStyle === 'wavy') {
    const topWave = new THREE.Mesh(new THREE.BoxGeometry(0.25, 0.09, 0.24), hairMat);
    topWave.position.set(0, 0.26, 0.02);
    head.add(topWave);
    // Subtle beard & jawline contour
    const beard = new THREE.Mesh(new THREE.BoxGeometry(0.23, 0.07, 0.18), hairMat);
    beard.position.set(0, 0.03, 0.04);
    head.add(beard);
  } else if (preset.hairStyle === 'bun') {
    const bun = new THREE.Mesh(new THREE.SphereGeometry(0.095, 12, 10), hairMat);
    bun.position.set(0, 0.31, -0.09);
    head.add(bun);
    const bangs = new THREE.Mesh(new THREE.BoxGeometry(0.23, 0.05, 0.06), hairMat);
    bangs.position.set(0, 0.21, 0.11);
    head.add(bangs);
  } else {
    // Parted short-medium hair
    const leftSide = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.07, 0.22), hairMat);
    leftSide.position.set(0.06, 0.25, 0.02);
    head.add(leftSide);
    const rightSide = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.06, 0.21), hairMat);
    rightSide.position.set(-0.07, 0.24, 0.02);
    head.add(rightSide);
  }
}

function buildHumanRig(characterKey) {
  const key = normalizeHumanKey(characterKey);
  const preset = HUMAN_PRESETS[key];

  const skinMat = new THREE.MeshStandardMaterial({
    color: preset.skin,
    roughness: 0.68,
    metalness: 0.04,
  });
  const hairMat = new THREE.MeshStandardMaterial({
    color: preset.hair,
    roughness: 0.78,
    metalness: 0.08,
  });
  const topMat = new THREE.MeshStandardMaterial({
    color: preset.top,
    roughness: 0.62,
    metalness: 0.12,
  });
  const accentMat = new THREE.MeshStandardMaterial({
    color: preset.topAccent,
    roughness: 0.42,
    metalness: 0.28,
  });
  const pantsMat = new THREE.MeshStandardMaterial({
    color: preset.pants,
    roughness: 0.74,
    metalness: 0.08,
  });
  const shoeMat = new THREE.MeshStandardMaterial({
    color: preset.shoes,
    roughness: 0.55,
    metalness: 0.16,
  });
  const scleraMat = new THREE.MeshBasicMaterial({ color: 0xf7f8fc });
  const irisMat = new THREE.MeshBasicMaterial({ color: preset.eyeColor });

  // Hips / pelvis root at Y = 0.86 standing
  const hips = new THREE.Group();
  hips.position.y = 0.86;

  const pelvis = new THREE.Mesh(new THREE.BoxGeometry(0.34, 0.13, 0.22), pantsMat);
  pelvis.position.y = 0.0;
  pelvis.castShadow = true;
  hips.add(pelvis);

  const belt = new THREE.Mesh(new THREE.BoxGeometry(0.35, 0.035, 0.23), accentMat);
  belt.position.y = 0.06;
  hips.add(belt);

  // Upper body (torso + neck + head)
  const torso = new THREE.Group();
  torso.position.y = 0.07;
  hips.add(torso);

  const waist = new THREE.Mesh(new THREE.BoxGeometry(0.33, 0.2, 0.21), topMat);
  waist.position.y = 0.11;
  waist.castShadow = true;
  torso.add(waist);

  const chest = new THREE.Mesh(new THREE.BoxGeometry(0.39, 0.28, 0.24), topMat);
  chest.position.y = 0.33;
  chest.castShadow = true;
  torso.add(chest);

  if (preset.accessory === 'hoodie_stripe') {
    const zip = new THREE.Mesh(new THREE.BoxGeometry(0.035, 0.42, 0.03), accentMat);
    zip.position.set(0, 0.24, 0.12);
    torso.add(zip);
  } else if (preset.accessory === 'collar') {
    const innerCollar = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.06, 0.16), scleraMat);
    innerCollar.position.set(0, 0.47, 0.03);
    torso.add(innerCollar);
  } else if (preset.accessory === 'trench') {
    const coatSkirt = new THREE.Mesh(new THREE.BoxGeometry(0.41, 0.22, 0.24), topMat);
    coatSkirt.position.set(0, -0.05, -0.01);
    torso.add(coatSkirt);
    const lapelL = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.32, 0.03), accentMat);
    lapelL.position.set(0.09, 0.31, 0.12);
    lapelL.rotation.z = 0.12;
    torso.add(lapelL);
    const lapelR = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.32, 0.03), accentMat);
    lapelR.position.set(-0.09, 0.31, 0.12);
    lapelR.rotation.z = -0.12;
    torso.add(lapelR);
  }

  // Neck + Head
  const neck = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.062, 0.1, 10), skinMat);
  neck.position.set(0, 0.5, 0);
  torso.add(neck);

  const head = new THREE.Group();
  head.position.set(0, 0.55, 0);
  torso.add(head);

  const cranium = new THREE.Mesh(new THREE.BoxGeometry(0.24, 0.25, 0.23), skinMat);
  cranium.position.y = 0.13;
  cranium.castShadow = true;
  head.add(cranium);

  // Ears
  for (const side of [-1, 1]) {
    const ear = new THREE.Mesh(new THREE.BoxGeometry(0.035, 0.07, 0.05), skinMat);
    ear.position.set(side * 0.13, 0.13, 0);
    head.add(ear);
  }

  // Eyes + Eyebrows + Nose (facing +Z)
  const nose = new THREE.Mesh(new THREE.BoxGeometry(0.032, 0.055, 0.035), skinMat);
  nose.position.set(0, 0.115, 0.125);
  head.add(nose);

  const eyelids = [];
  for (const side of [-1, 1]) {
    const eyeWhite = new THREE.Mesh(new THREE.BoxGeometry(0.046, 0.032, 0.014), scleraMat);
    eyeWhite.position.set(side * 0.052, 0.15, 0.114);
    head.add(eyeWhite);

    const pupil = new THREE.Mesh(new THREE.BoxGeometry(0.024, 0.026, 0.016), irisMat);
    pupil.position.set(side * 0.052, 0.15, 0.116);
    head.add(pupil);

    const eyelid = new THREE.Mesh(new THREE.BoxGeometry(0.052, 0.038, 0.019), skinMat);
    eyelid.position.set(side * 0.052, 0.15, 0.117);
    eyelid.scale.y = 0.01;
    head.add(eyelid);
    eyelids.push(eyelid);

    const brow = new THREE.Mesh(new THREE.BoxGeometry(0.05, 0.015, 0.018), hairMat);
    brow.position.set(side * 0.052, 0.18, 0.116);
    head.add(brow);
  }

  buildHumanHair(head, preset, hairMat);

  if (preset.accessory === 'headphones') {
    const band = new THREE.Mesh(new THREE.TorusGeometry(0.145, 0.018, 8, 20, Math.PI), accentMat);
    band.position.set(0, 0.16, 0);
    head.add(band);
    for (const side of [-1, 1]) {
      const cup = new THREE.Mesh(new THREE.CylinderGeometry(0.048, 0.048, 0.036, 12), accentMat);
      cup.rotation.z = Math.PI / 2;
      cup.position.set(side * 0.145, 0.14, 0);
      head.add(cup);
    }
  } else if (preset.accessory === 'glasses') {
    const frameMat = new THREE.MeshStandardMaterial({ color: 0x111426, roughness: 0.3, metalness: 0.7 });
    const bridge = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.014, 0.018), frameMat);
    bridge.position.set(0, 0.155, 0.125);
    head.add(bridge);
    for (const side of [-1, 1]) {
      const lensRim = new THREE.Mesh(new THREE.BoxGeometry(0.068, 0.046, 0.016), frameMat);
      lensRim.position.set(side * 0.052, 0.152, 0.124);
      head.add(lensRim);
    }
  }

  // Articulated Arms (Shoulder -> UpperArm -> Elbow -> Forearm + Hand)
  function makeArticulatedArm(side) {
    const shoulder = new THREE.Group();
    shoulder.position.set(side * 0.245, 0.43, 0);

    const upperArm = new THREE.Mesh(new THREE.BoxGeometry(0.105, 0.25, 0.105), topMat);
    upperArm.position.y = -0.125;
    upperArm.castShadow = true;
    shoulder.add(upperArm);

    const elbow = new THREE.Group();
    elbow.position.set(0, -0.25, 0);
    shoulder.add(elbow);

    const sleeveMat = preset.accessory === 'trench' || preset.accessory === 'collar' ? topMat : skinMat;
    const forearm = new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.22, 0.09), sleeveMat);
    forearm.position.y = -0.11;
    forearm.castShadow = true;
    elbow.add(forearm);

    const hand = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.085, 0.085), skinMat);
    hand.position.y = -0.245;
    elbow.add(hand);

    torso.add(shoulder);
    return { shoulder, elbow };
  }
  const leftArm = makeArticulatedArm(1);
  const rightArm = makeArticulatedArm(-1);

  // Articulated Legs (Hip -> Thigh -> Knee -> Shin + Shoe)
  // Hip sits at y = -0.04 (world y = 0.82); total leg reach = 0.38 + 0.36 + 0.08 = 0.82 -> feet flush on Y=0
  function makeArticulatedLeg(side) {
    const hip = new THREE.Group();
    hip.position.set(side * 0.1, -0.04, 0);

    const thigh = new THREE.Mesh(new THREE.BoxGeometry(0.138, 0.38, 0.145), pantsMat);
    thigh.position.y = -0.19;
    thigh.castShadow = true;
    hip.add(thigh);

    const knee = new THREE.Group();
    knee.position.set(0, -0.38, 0);
    hip.add(knee);

    const shin = new THREE.Mesh(new THREE.BoxGeometry(0.122, 0.36, 0.132), pantsMat);
    shin.position.y = -0.18;
    shin.castShadow = true;
    knee.add(shin);

    const shoe = new THREE.Mesh(new THREE.BoxGeometry(0.132, 0.09, 0.205), shoeMat);
    shoe.position.set(0, -0.395, 0.035);
    shoe.castShadow = true;
    knee.add(shoe);

    hips.add(hip);
    return { hip, knee };
  }
  const leftLeg = makeArticulatedLeg(1);
  const rightLeg = makeArticulatedLeg(-1);

  return {
    phaseOffset: preset.phaseOffset,
    blinkTimer: 1.8 + Math.random() * 2.8,
    blinkProgress: 0,
    hips,
    torso,
    head,
    eyelids,
    leftShoulder: leftArm.shoulder,
    leftElbow: leftArm.elbow,
    rightShoulder: rightArm.shoulder,
    rightElbow: rightArm.elbow,
    leftHip: leftLeg.hip,
    leftKnee: leftLeg.knee,
    rightHip: rightLeg.hip,
    rightKnee: rightLeg.knee,
  };
}

export class SalonAvatarInstance {
  constructor({ uid, displayName, characterKey, isLocal }) {
    this.uid = uid;
    this.displayName = displayName || 'Kullanıcı';
    this.characterKey = normalizeHumanKey(characterKey);
    this.isLocal = Boolean(isLocal);

    this.root = new THREE.Group();
    this.root.name = `Avatar_${uid}`;

    this.targetPos = new THREE.Vector3(0, 0, 5.5);
    this.targetRotY = Math.PI;
    this.animState = 'idle';
    this.isSpeaking = false;
    this.walkPhase = Math.random() * Math.PI * 2;
    this.mixer = null;
    this.actions = {};
    this.activeActionName = null;

    this.speakRingMat = new THREE.MeshBasicMaterial({
      color: 0x55e6e0,
      transparent: true,
      opacity: 0.0,
      side: THREE.DoubleSide,
    });
    this.speakRing = new THREE.Mesh(
      new THREE.RingGeometry(0.36, 0.46, 28),
      this.speakRingMat,
    );
    this.speakRing.rotation.x = -Math.PI / 2;
    this.speakRing.position.y = 0.025;
    this.root.add(this.speakRing);

    this.modelContainer = new THREE.Group();
    this.root.add(this.modelContainer);

    this.rig = buildHumanRig(this.characterKey);
    this.modelContainer.add(this.rig.hips);

    this.nameSprite = createNameTagSprite(this.displayName);
    this.nameSprite.position.set(0, 2.02, 0);
    this.root.add(this.nameSprite);

    if (this.isLocal) {
      this.modelContainer.visible = false;
      this.nameSprite.visible = false;
      this.speakRing.visible = false;
    } else {
      this._attemptGlbUpgrade();
    }
  }

  async _attemptGlbUpgrade() {
    const gltf = await tryLoadCustomGlb(this.characterKey);
    if (!gltf || !this.root.parent) return;

    const clone = gltf.scene.clone(true);
    const box = new THREE.Box3().setFromObject(clone);
    const size = new THREE.Vector3();
    box.getSize(size);
    const scale = size.y > 0.01 ? 1.72 / size.y : 1;
    clone.scale.setScalar(scale);

    const postBox = new THREE.Box3().setFromObject(clone);
    clone.position.y -= postBox.min.y;

    this.modelContainer.clear();
    this.modelContainer.add(clone);
    this.rig = null;

    if (gltf.animations && gltf.animations.length > 0) {
      this.mixer = new THREE.AnimationMixer(clone);
      for (const clip of gltf.animations) {
        const lower = clip.name.toLowerCase();
        if (lower.includes('idle')) this.actions.idle = this.mixer.clipAction(clip);
        else if (lower.includes('walk') || lower.includes('run')) this.actions.walk = this.mixer.clipAction(clip);
        else if (lower.includes('sit')) this.actions.sit = this.mixer.clipAction(clip);
      }
      if (!this.actions.idle) {
        this.actions.idle = this.mixer.clipAction(gltf.animations[0]);
      }
    }
  }

  setState({ x, y, z, rotY, animState, displayName, characterKey }) {
    if (typeof x === 'number' && typeof z === 'number') {
      this.targetPos.set(x, typeof y === 'number' ? y : 0, z);
    }
    if (typeof rotY === 'number') {
      this.targetRotY = rotY;
    }
    if (animState) {
      this.animState = animState;
    }
    if (displayName && displayName !== this.displayName) {
      this.displayName = displayName;
      this.root.remove(this.nameSprite);
      if (this.nameSprite.material.map) this.nameSprite.material.map.dispose();
      this.nameSprite.material.dispose();
      this.nameSprite = createNameTagSprite(displayName);
      this.nameSprite.position.set(0, 2.02, 0);
      this.nameSprite.visible = !this.isLocal;
      this.root.add(this.nameSprite);
    }
    const nextKey = normalizeHumanKey(characterKey);
    if (characterKey && nextKey !== this.characterKey && this.rig) {
      this.characterKey = nextKey;
      this.modelContainer.clear();
      this.rig = buildHumanRig(nextKey);
      this.modelContainer.add(this.rig.hips);
      if (!this.isLocal) {
        this._attemptGlbUpgrade();
      }
    }
  }

  snapToTarget() {
    this.root.position.copy(this.targetPos);
    this.root.rotation.y = this.targetRotY;
  }

  update(dt, elapsedSec) {
    if (this.isLocal) return;

    const posAlpha = 1 - Math.exp(-12 * dt);
    this.root.position.lerp(this.targetPos, posAlpha);

    let diff = this.targetRotY - this.root.rotation.y;
    while (diff > Math.PI) diff -= Math.PI * 2;
    while (diff < -Math.PI) diff += Math.PI * 2;
    this.root.rotation.y += diff * (1 - Math.exp(-14 * dt));

    if (this.isSpeaking) {
      const pulse = 0.65 + 0.35 * Math.sin(elapsedSec * 9.0);
      this.speakRingMat.opacity = pulse;
      const scale = 1.0 + 0.14 * Math.sin(elapsedSec * 9.0);
      this.speakRing.scale.set(scale, scale, 1);
    } else {
      this.speakRingMat.opacity = THREE.MathUtils.damp(this.speakRingMat.opacity, 0, 10, dt);
    }

    const isSeated = this.animState === 'sit';
    this.nameSprite.position.y = THREE.MathUtils.damp(
      this.nameSprite.position.y,
      isSeated ? 1.66 : 2.02,
      10,
      dt,
    );

    if (this.mixer) {
      const desired = this.actions[this.animState] || this.actions.idle;
      if (desired && this.activeActionName !== this.animState) {
        const prev = this.activeActionName ? this.actions[this.activeActionName] : null;
        desired.reset().fadeIn(0.18).play();
        if (prev && prev !== desired) prev.fadeOut(0.18);
        this.activeActionName = this.animState;
      }
      this.mixer.update(dt);
      return;
    }

    if (!this.rig) return;
    const r = this.rig;
    const t = elapsedSec + r.phaseOffset;

    // Natural eye blinking
    r.blinkTimer -= dt;
    if (r.blinkTimer <= 0 && r.blinkProgress <= 0) {
      r.blinkProgress = 0.001;
      r.blinkTimer = 2.6 + Math.random() * 3.2;
    }
    let eyelidScale = 0.01;
    if (r.blinkProgress > 0) {
      r.blinkProgress += dt * 7.8;
      if (r.blinkProgress >= Math.PI) {
        r.blinkProgress = 0;
        eyelidScale = 0.01;
      } else {
        eyelidScale = Math.max(0.01, Math.sin(r.blinkProgress));
      }
    }
    if (r.eyelids) {
      for (const lid of r.eyelids) {
        lid.scale.y = eyelidScale;
      }
    }

    let targetHipsX = 0;
    let targetHipsY = 0.86;
    let targetHipsZ = 0;
    let targetHipsRotZ = 0;
    let targetHipsRotY = 0;
    let targetTorsoX = 0;
    let targetTorsoY = 0;
    let targetTorsoZ = 0;
    let targetHeadX = 0;
    let targetHeadY = 0;
    let targetHeadZ = 0;
    let targetShoulderLX = 0;
    let targetShoulderLZ = 0.05;
    let targetElbowLX = -0.2;
    let targetShoulderRX = 0;
    let targetShoulderRZ = -0.05;
    let targetElbowRX = -0.2;
    let targetHipLX = 0;
    let targetKneeLX = 0.04;
    let targetHipRX = 0;
    let targetKneeRX = 0.04;

    if (this.animState === 'walk') {
      this.walkPhase += dt * 9.8;
      const swing = Math.sin(this.walkPhase);
      const doubleStep = Math.abs(swing);
      const strideCos = Math.cos(this.walkPhase);

      targetHipsX = swing * 0.024;
      targetHipsY = 0.855 + doubleStep * 0.052;
      targetHipsRotZ = -swing * 0.055;
      targetHipsRotY = swing * 0.085;
      targetTorsoX = 0.085 + doubleStep * 0.025;
      targetTorsoY = -swing * 0.11;
      targetTorsoZ = swing * 0.03;
      targetHeadX = -0.04 + Math.sin(this.walkPhase * 2) * 0.018;
      targetHeadY = swing * 0.04;

      // Natural asymmetric stride with crisp knee lift
      targetHipLX = swing * 0.62;
      targetHipRX = -swing * 0.62;
      targetKneeLX = Math.max(0, -strideCos * 0.68) + Math.max(0, -swing * 0.34) + 0.08;
      targetKneeRX = Math.max(0, strideCos * 0.68) + Math.max(0, swing * 0.34) + 0.08;

      // Natural counter-swinging arms with relaxed elbows
      targetShoulderLX = -swing * 0.54;
      targetShoulderRX = swing * 0.54;
      targetShoulderLZ = 0.09;
      targetShoulderRZ = -0.09;
      targetElbowLX = -0.32 - Math.max(0, -swing * 0.34);
      targetElbowRX = -0.32 - Math.max(0, swing * 0.34);
    } else if (this.animState === 'sit') {
      // Relaxed grounded cinema posture with subtle watching drift
      const breath = Math.sin(t * 1.65);
      targetHipsY = 0.5 + breath * 0.006;
      targetHipsZ = -0.06;
      targetTorsoX = -0.09 + breath * 0.014;
      targetTorsoZ = Math.sin(t * 0.55) * 0.015;
      targetHeadX = 0.045 + Math.sin(t * 0.9) * 0.022;
      targetHeadY = Math.sin(t * 0.48) * 0.085;
      targetHeadZ = Math.sin(t * 0.4) * 0.025;

      targetHipLX = -Math.PI / 2 + 0.05;
      targetHipRX = -Math.PI / 2 + 0.05;
      targetKneeLX = Math.PI / 2 - 0.14;
      targetKneeRX = Math.PI / 2 - 0.14;

      // Hands resting naturally forward near thighs/armrests
      targetShoulderLX = -0.46 + breath * 0.012;
      targetShoulderRX = -0.46 + breath * 0.012;
      targetShoulderLZ = 0.18;
      targetShoulderRZ = -0.18;
      targetElbowLX = -0.82 + Math.sin(t * 0.95) * 0.045;
      targetElbowRX = -0.82 - Math.sin(t * 0.95) * 0.045;
    } else {
      // Alive breathing idle with gentle weight shift between feet
      const breath = Math.sin(t * 1.85);
      const sway = Math.sin(t * 0.62);
      targetHipsX = sway * 0.028;
      targetHipsY = 0.86 + breath * 0.015;
      targetHipsRotZ = -sway * 0.032;
      targetTorsoX = breath * 0.022;
      targetTorsoY = Math.sin(t * 0.45) * 0.045;
      targetTorsoZ = sway * 0.018;
      targetHeadX = Math.sin(t * 0.72) * 0.03;
      targetHeadY = Math.sin(t * 0.58) * 0.13;
      targetHeadZ = Math.sin(t * 0.41) * 0.035;

      targetShoulderLX = Math.sin(t * 1.35) * 0.045 - breath * 0.02;
      targetShoulderRX = -Math.sin(t * 1.35) * 0.045 - breath * 0.02;
      targetShoulderLZ = 0.08 + breath * 0.02;
      targetShoulderRZ = -0.08 - breath * 0.02;
      targetElbowLX = -0.24 + Math.sin(t * 1.5) * 0.04;
      targetElbowRX = -0.24 - Math.sin(t * 1.5) * 0.04;

      // Subtle relaxed stance compensation
      targetHipLX = Math.max(0, -sway * 0.05);
      targetHipRX = Math.max(0, sway * 0.05);
      targetKneeLX = Math.max(0, sway * 0.08) + 0.03;
      targetKneeRX = Math.max(0, -sway * 0.08) + 0.03;
    }

    if (this.isSpeaking) {
      targetHeadY += Math.sin(elapsedSec * 4.8) * 0.11;
      targetHeadX += Math.sin(elapsedSec * 7.6) * 0.05;
      targetTorsoX += 0.035 + Math.sin(elapsedSec * 3.8) * 0.022;
      targetElbowLX -= 0.14 + Math.sin(elapsedSec * 5.2) * 0.08;
      targetElbowRX -= 0.14 - Math.sin(elapsedSec * 5.2) * 0.08;
    }

    const blend = 11.5;
    r.hips.position.x = THREE.MathUtils.damp(r.hips.position.x, targetHipsX, blend, dt);
    r.hips.position.y = THREE.MathUtils.damp(r.hips.position.y, targetHipsY, blend, dt);
    r.hips.position.z = THREE.MathUtils.damp(r.hips.position.z, targetHipsZ, blend, dt);
    r.hips.rotation.y = THREE.MathUtils.damp(r.hips.rotation.y, targetHipsRotY, blend, dt);
    r.hips.rotation.z = THREE.MathUtils.damp(r.hips.rotation.z, targetHipsRotZ, blend, dt);

    r.torso.rotation.x = THREE.MathUtils.damp(r.torso.rotation.x, targetTorsoX, blend, dt);
    r.torso.rotation.y = THREE.MathUtils.damp(r.torso.rotation.y, targetTorsoY, blend, dt);
    r.torso.rotation.z = THREE.MathUtils.damp(r.torso.rotation.z, targetTorsoZ, blend, dt);

    r.head.rotation.x = THREE.MathUtils.damp(r.head.rotation.x, targetHeadX, 10, dt);
    r.head.rotation.y = THREE.MathUtils.damp(r.head.rotation.y, targetHeadY, 10, dt);
    r.head.rotation.z = THREE.MathUtils.damp(r.head.rotation.z, targetHeadZ, 10, dt);

    r.leftShoulder.rotation.x = THREE.MathUtils.damp(r.leftShoulder.rotation.x, targetShoulderLX, 13, dt);
    r.leftShoulder.rotation.z = THREE.MathUtils.damp(r.leftShoulder.rotation.z, targetShoulderLZ, 13, dt);
    r.leftElbow.rotation.x = THREE.MathUtils.damp(r.leftElbow.rotation.x, targetElbowLX, 13, dt);
    r.rightShoulder.rotation.x = THREE.MathUtils.damp(r.rightShoulder.rotation.x, targetShoulderRX, 13, dt);
    r.rightShoulder.rotation.z = THREE.MathUtils.damp(r.rightShoulder.rotation.z, targetShoulderRZ, 13, dt);
    r.rightElbow.rotation.x = THREE.MathUtils.damp(r.rightElbow.rotation.x, targetElbowRX, 13, dt);

    r.leftHip.rotation.x = THREE.MathUtils.damp(r.leftHip.rotation.x, targetHipLX, 13, dt);
    r.leftKnee.rotation.x = THREE.MathUtils.damp(r.leftKnee.rotation.x, targetKneeLX, 13, dt);
    r.rightHip.rotation.x = THREE.MathUtils.damp(r.rightHip.rotation.x, targetHipRX, 13, dt);
    r.rightKnee.rotation.x = THREE.MathUtils.damp(r.rightKnee.rotation.x, targetKneeRX, 13, dt);
  }

  dispose() {
    if (this.nameSprite.material.map) this.nameSprite.material.map.dispose();
    this.nameSprite.material.dispose();
    this.speakRing.geometry.dispose();
    this.speakRingMat.dispose();
  }
}
