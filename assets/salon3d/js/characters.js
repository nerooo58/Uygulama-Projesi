import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';

const gltfLoader = new GLTFLoader();
const customGlbCache = new Map();

// Shared static human part geometries so up to 5 avatars share GPU buffers cleanly.
const SHARED_GEOS = {
  pelvis: new THREE.BoxGeometry(0.34, 0.13, 0.22),
  belt: new THREE.BoxGeometry(0.35, 0.035, 0.23),
  waist: new THREE.BoxGeometry(0.33, 0.2, 0.21),
  chest: new THREE.BoxGeometry(0.39, 0.28, 0.24),
  neck: new THREE.CylinderGeometry(0.055, 0.062, 0.1, 8),
  cranium: new THREE.BoxGeometry(0.24, 0.25, 0.23),
  ear: new THREE.BoxGeometry(0.035, 0.07, 0.05),
  nose: new THREE.BoxGeometry(0.032, 0.055, 0.035),
  mouth: new THREE.BoxGeometry(0.068, 0.013, 0.014),
  cheek: new THREE.BoxGeometry(0.044, 0.02, 0.012),
  eyeWhite: new THREE.BoxGeometry(0.046, 0.032, 0.014),
  pupil: new THREE.BoxGeometry(0.024, 0.026, 0.016),
  eyelid: new THREE.BoxGeometry(0.052, 0.038, 0.019),
  brow: new THREE.BoxGeometry(0.05, 0.015, 0.018),
  crown: new THREE.BoxGeometry(0.27, 0.08, 0.26),
  backHair: new THREE.BoxGeometry(0.26, 0.18, 0.06),
  sideburn: new THREE.BoxGeometry(0.03, 0.11, 0.08),
  shoulderCap: new THREE.BoxGeometry(0.128, 0.095, 0.132),
  collarRing: new THREE.BoxGeometry(0.24, 0.05, 0.18),
  upperArm: new THREE.BoxGeometry(0.105, 0.25, 0.105),
  forearm: new THREE.BoxGeometry(0.09, 0.22, 0.09),
  hand: new THREE.BoxGeometry(0.08, 0.085, 0.085),
  thigh: new THREE.BoxGeometry(0.138, 0.38, 0.145),
  shin: new THREE.BoxGeometry(0.122, 0.36, 0.132),
  shoe: new THREE.BoxGeometry(0.132, 0.075, 0.205),
  shoeSole: new THREE.BoxGeometry(0.14, 0.024, 0.222),
  shoeToe: new THREE.BoxGeometry(0.124, 0.045, 0.055),
  speakRing: new THREE.RingGeometry(0.36, 0.46, 20),
  shadowQuad: new THREE.PlaneGeometry(0.74, 0.74),
};
for (const geo of Object.values(SHARED_GEOS)) {
  geo.userData.shared = true;
}

function createAvatarShadowTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 48;
  canvas.height = 48;
  const ctx = canvas.getContext('2d');
  const grad = ctx.createRadialGradient(24, 24, 3, 24, 24, 22);
  grad.addColorStop(0, 'rgba(2, 4, 12, 0.50)');
  grad.addColorStop(1, 'rgba(2, 4, 12, 0)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, 48, 48);
  const tex = new THREE.CanvasTexture(canvas);
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  tex.userData.shared = true;
  return tex;
}

const SHARED_AVATAR_SHADOW_MAT = new THREE.MeshBasicMaterial({
  map: createAvatarShadowTexture(),
  transparent: true,
  depthWrite: false,
});
SHARED_AVATAR_SHADOW_MAT.userData.shared = true;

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

function createNameTagSprite(displayName, accentHex) {
  const label = (displayName || 'Kullanıcı').trim().slice(0, 20);
  const canvas = document.createElement('canvas');
  canvas.width = 256;
  canvas.height = 56;
  const ctx = canvas.getContext('2d');

  ctx.clearRect(0, 0, canvas.width, canvas.height);
  const w = canvas.width - 16;
  const h = 38;
  const x = 8;
  const y = 9;
  const r = 19;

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

  const accentCss = typeof accentHex === 'number'
    ? `#${accentHex.toString(16).padStart(6, '0')}`
    : '#55e6e0';
  ctx.fillStyle = 'rgba(11, 14, 30, 0.88)';
  ctx.fill();
  ctx.lineWidth = 2.4;
  ctx.strokeStyle = accentCss;
  ctx.stroke();

  ctx.fillStyle = '#f4f5ff';
  ctx.font = '700 20px sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(label, canvas.width / 2, y + h / 2 + 1);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  const mat = new THREE.SpriteMaterial({ map: tex, transparent: true, depthTest: false });
  const sprite = new THREE.Sprite(mat);
  sprite.scale.set(1.22, 0.27, 1);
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

function disposeObjectSubtree(root) {
  root.traverse((obj) => {
    if (obj.geometry && !obj.geometry.userData?.shared) {
      obj.geometry.dispose();
    }
    if (obj.material) {
      const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
      for (const m of mats) {
        if (m.userData?.shared) continue;
        if (m.map && !m.map.userData?.shared) m.map.dispose();
        m.dispose();
      }
    }
  });
}

function buildHumanHair(head, preset, hairMat) {
  const crown = new THREE.Mesh(SHARED_GEOS.crown, hairMat);
  crown.position.set(0, 0.24, -0.01);
  head.add(crown);

  const backHair = new THREE.Mesh(SHARED_GEOS.backHair, hairMat);
  backHair.position.set(0, 0.15, -0.12);
  head.add(backHair);

  // Subtle sideburns / temple framing hair
  for (const side of [-1, 1]) {
    const sb = new THREE.Mesh(SHARED_GEOS.sideburn, hairMat);
    sb.position.set(side * 0.118, 0.165, 0.01);
    head.add(sb);
  }

  if (preset.hairStyle === 'swept') {
    const swoop = new THREE.Mesh(new THREE.BoxGeometry(0.22, 0.07, 0.11), hairMat);
    swoop.position.set(0.02, 0.26, 0.09);
    swoop.rotation.z = -0.12;
    head.add(swoop);
  } else if (preset.hairStyle === 'long') {
    const drape = new THREE.Mesh(new THREE.BoxGeometry(0.27, 0.34, 0.08), hairMat);
    drape.position.set(0, 0.02, -0.12);
    head.add(drape);
    const lockGeo = new THREE.BoxGeometry(0.06, 0.24, 0.07);
    for (const side of [-1, 1]) {
      const lock = new THREE.Mesh(lockGeo, hairMat);
      lock.position.set(side * 0.12, 0.06, 0.05);
      head.add(lock);
    }
  } else if (preset.hairStyle === 'wavy') {
    const topWave = new THREE.Mesh(new THREE.BoxGeometry(0.25, 0.09, 0.24), hairMat);
    topWave.position.set(0, 0.26, 0.02);
    head.add(topWave);
    const beard = new THREE.Mesh(new THREE.BoxGeometry(0.23, 0.07, 0.18), hairMat);
    beard.position.set(0, 0.03, 0.04);
    head.add(beard);
  } else if (preset.hairStyle === 'bun') {
    const bun = new THREE.Mesh(new THREE.SphereGeometry(0.095, 10, 8), hairMat);
    bun.position.set(0, 0.31, -0.09);
    head.add(bun);
    const bangs = new THREE.Mesh(new THREE.BoxGeometry(0.23, 0.05, 0.06), hairMat);
    bangs.position.set(0, 0.21, 0.11);
    head.add(bangs);
  } else {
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

  const skinMat = new THREE.MeshLambertMaterial({ color: preset.skin });
  const hairMat = new THREE.MeshLambertMaterial({ color: preset.hair });
  const topMat = new THREE.MeshLambertMaterial({ color: preset.top });
  const accentMat = new THREE.MeshLambertMaterial({ color: preset.topAccent });
  const pantsMat = new THREE.MeshLambertMaterial({ color: preset.pants });
  const shoeMat = new THREE.MeshLambertMaterial({ color: preset.shoes });
  const scleraMat = new THREE.MeshBasicMaterial({ color: 0xf7f8fc });
  const irisMat = new THREE.MeshBasicMaterial({ color: preset.eyeColor });

  const hips = new THREE.Group();
  hips.position.y = 0.86;

  const pelvis = new THREE.Mesh(SHARED_GEOS.pelvis, pantsMat);
  hips.add(pelvis);

  const belt = new THREE.Mesh(SHARED_GEOS.belt, accentMat);
  belt.position.y = 0.06;
  hips.add(belt);

  const torso = new THREE.Group();
  torso.position.y = 0.07;
  hips.add(torso);

  const waist = new THREE.Mesh(SHARED_GEOS.waist, topMat);
  waist.position.y = 0.11;
  torso.add(waist);

  const chest = new THREE.Mesh(SHARED_GEOS.chest, topMat);
  chest.position.y = 0.33;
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
    const lapelGeo = new THREE.BoxGeometry(0.08, 0.32, 0.03);
    const lapelL = new THREE.Mesh(lapelGeo, accentMat);
    lapelL.position.set(0.09, 0.31, 0.12);
    lapelL.rotation.z = 0.12;
    torso.add(lapelL);
    const lapelR = new THREE.Mesh(lapelGeo, accentMat);
    lapelR.position.set(-0.09, 0.31, 0.12);
    lapelR.rotation.z = -0.12;
    torso.add(lapelR);
  }

  const neck = new THREE.Mesh(SHARED_GEOS.neck, skinMat);
  neck.position.set(0, 0.5, 0);
  torso.add(neck);

  const collarRing = new THREE.Mesh(SHARED_GEOS.collarRing, topMat);
  collarRing.position.set(0, 0.468, -0.01);
  torso.add(collarRing);

  const head = new THREE.Group();
  head.position.set(0, 0.55, 0);
  torso.add(head);

  const cranium = new THREE.Mesh(SHARED_GEOS.cranium, skinMat);
  cranium.position.y = 0.13;
  head.add(cranium);

  for (const side of [-1, 1]) {
    const ear = new THREE.Mesh(SHARED_GEOS.ear, skinMat);
    ear.position.set(side * 0.13, 0.13, 0);
    head.add(ear);
  }

  const nose = new THREE.Mesh(SHARED_GEOS.nose, skinMat);
  nose.position.set(0, 0.115, 0.125);
  head.add(nose);

  const mouthMat = new THREE.MeshBasicMaterial({ color: 0x9b5a55 });
  const mouth = new THREE.Mesh(SHARED_GEOS.mouth, mouthMat);
  mouth.position.set(0, 0.068, 0.116);
  head.add(mouth);

  const cheekMat = new THREE.MeshBasicMaterial({
    color: 0xe88b8b,
    transparent: true,
    opacity: 0.28,
  });
  for (const side of [-1, 1]) {
    const cheek = new THREE.Mesh(SHARED_GEOS.cheek, cheekMat);
    cheek.position.set(side * 0.072, 0.105, 0.115);
    head.add(cheek);
  }

  const eyelids = [];
  for (const side of [-1, 1]) {
    const eyeWhite = new THREE.Mesh(SHARED_GEOS.eyeWhite, scleraMat);
    eyeWhite.position.set(side * 0.052, 0.15, 0.114);
    head.add(eyeWhite);

    const pupil = new THREE.Mesh(SHARED_GEOS.pupil, irisMat);
    pupil.position.set(side * 0.052, 0.15, 0.116);
    head.add(pupil);

    const eyelid = new THREE.Mesh(SHARED_GEOS.eyelid, skinMat);
    eyelid.position.set(side * 0.052, 0.15, 0.117);
    eyelid.scale.y = 0.01;
    head.add(eyelid);
    eyelids.push(eyelid);

    const brow = new THREE.Mesh(SHARED_GEOS.brow, hairMat);
    brow.position.set(side * 0.052, 0.18, 0.116);
    head.add(brow);
  }

  buildHumanHair(head, preset, hairMat);

  if (preset.accessory === 'headphones') {
    const ledMat = new THREE.MeshBasicMaterial({ color: preset.topAccent });
    const band = new THREE.Mesh(new THREE.TorusGeometry(0.145, 0.018, 6, 14, Math.PI), accentMat);
    band.position.set(0, 0.16, 0);
    head.add(band);
    const cupGeo = new THREE.CylinderGeometry(0.052, 0.052, 0.036, 10);
    const ledRingGeo = new THREE.TorusGeometry(0.04, 0.006, 5, 12);
    for (const side of [-1, 1]) {
      const cup = new THREE.Mesh(cupGeo, topMat);
      cup.rotation.z = Math.PI / 2;
      cup.position.set(side * 0.145, 0.14, 0);
      head.add(cup);

      const ledRing = new THREE.Mesh(ledRingGeo, ledMat);
      ledRing.rotation.y = Math.PI / 2;
      ledRing.position.set(side * 0.164, 0.14, 0);
      head.add(ledRing);
    }
  } else if (preset.accessory === 'glasses') {
    const frameMat = new THREE.MeshLambertMaterial({ color: 0x111426 });
    const lensMat = new THREE.MeshBasicMaterial({
      color: 0x8be9fd,
      transparent: true,
      opacity: 0.22,
    });
    const bridge = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.014, 0.018), frameMat);
    bridge.position.set(0, 0.155, 0.125);
    head.add(bridge);
    const lensRimGeo = new THREE.BoxGeometry(0.068, 0.046, 0.016);
    const lensGeo = new THREE.BoxGeometry(0.054, 0.034, 0.012);
    for (const side of [-1, 1]) {
      const lensRim = new THREE.Mesh(lensRimGeo, frameMat);
      lensRim.position.set(side * 0.052, 0.152, 0.124);
      head.add(lensRim);

      const lens = new THREE.Mesh(lensGeo, lensMat);
      lens.position.set(side * 0.052, 0.152, 0.127);
      head.add(lens);
    }
  }

  function makeArticulatedArm(side) {
    const shoulder = new THREE.Group();
    shoulder.position.set(side * 0.245, 0.43, 0);

    const shoulderCap = new THREE.Mesh(SHARED_GEOS.shoulderCap, topMat);
    shoulderCap.position.y = -0.015;
    shoulder.add(shoulderCap);

    const upperArm = new THREE.Mesh(SHARED_GEOS.upperArm, topMat);
    upperArm.position.y = -0.125;
    shoulder.add(upperArm);

    const elbow = new THREE.Group();
    elbow.position.set(0, -0.25, 0);
    shoulder.add(elbow);

    const sleeveMat = preset.accessory === 'trench' || preset.accessory === 'collar' ? topMat : skinMat;
    const forearm = new THREE.Mesh(SHARED_GEOS.forearm, sleeveMat);
    forearm.position.y = -0.11;
    elbow.add(forearm);

    const hand = new THREE.Mesh(SHARED_GEOS.hand, skinMat);
    hand.position.y = -0.245;
    elbow.add(hand);

    torso.add(shoulder);
    return { shoulder, elbow };
  }
  const leftArm = makeArticulatedArm(1);
  const rightArm = makeArticulatedArm(-1);

  const soleMat = new THREE.MeshLambertMaterial({ color: 0xeff3ff });
  function makeArticulatedLeg(side) {
    const hip = new THREE.Group();
    hip.position.set(side * 0.1, -0.04, 0);

    const thigh = new THREE.Mesh(SHARED_GEOS.thigh, pantsMat);
    thigh.position.y = -0.19;
    hip.add(thigh);

    const knee = new THREE.Group();
    knee.position.set(0, -0.38, 0);
    hip.add(knee);

    const shin = new THREE.Mesh(SHARED_GEOS.shin, pantsMat);
    shin.position.y = -0.18;
    knee.add(shin);

    const ankle = new THREE.Group();
    ankle.position.set(0, -0.37, 0);
    knee.add(ankle);

    const shoe = new THREE.Mesh(SHARED_GEOS.shoe, shoeMat);
    shoe.position.set(0, -0.015, 0.032);
    ankle.add(shoe);

    const shoeToe = new THREE.Mesh(SHARED_GEOS.shoeToe, shoeMat);
    shoeToe.position.set(0, -0.03, 0.115);
    ankle.add(shoeToe);

    const sole = new THREE.Mesh(SHARED_GEOS.shoeSole, soleMat);
    sole.position.set(0, -0.062, 0.038);
    ankle.add(sole);

    hips.add(hip);
    return { hip, knee, ankle };
  }
  const leftLeg = makeArticulatedLeg(1);
  const rightLeg = makeArticulatedLeg(-1);

  return {
    phaseOffset: preset.phaseOffset,
    accentHex: preset.topAccent,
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
    leftAnkle: leftLeg.ankle,
    rightHip: rightLeg.hip,
    rightKnee: rightLeg.knee,
    rightAnkle: rightLeg.ankle,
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
    this.predictedTarget = new THREE.Vector3(0, 0, 5.5);
    this.targetVx = 0;
    this.targetVz = 0;
    this.lastPacketAtMs = performance.now();
    this.lastSeq = 0;
    this.visualGroundSpeed = 0;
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
    this.speakRing = new THREE.Mesh(SHARED_GEOS.speakRing, this.speakRingMat);
    this.speakRing.rotation.x = -Math.PI / 2;
    this.speakRing.position.y = 0.025;
    this.root.add(this.speakRing);

    this.modelContainer = new THREE.Group();
    this.root.add(this.modelContainer);

    if (this.isLocal) {
      this.rig = null;
      this.nameSprite = null;
      this.shadowQuad = null;
      this.modelContainer.visible = false;
      this.speakRing.visible = false;
    } else {
      this.shadowQuad = new THREE.Mesh(SHARED_GEOS.shadowQuad, SHARED_AVATAR_SHADOW_MAT);
      this.shadowQuad.rotation.x = -Math.PI / 2;
      this.shadowQuad.position.y = 0.012;
      this.root.add(this.shadowQuad);

      this.rig = buildHumanRig(this.characterKey);
      this.speakRingMat.color.setHex(this.rig.accentHex || 0x55e6e0);
      this.modelContainer.add(this.rig.hips);
      this.nameSprite = createNameTagSprite(this.displayName, this.rig.accentHex);
      this.nameSprite.position.set(0, 2.02, 0);
      this.root.add(this.nameSprite);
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

    disposeObjectSubtree(this.modelContainer);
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

  setState({ x, y, z, vx, vz, rotY, animState, seq, displayName, characterKey }) {
    if (typeof seq === 'number' && seq > 0) {
      if (this.lastSeq > 0 && seq < this.lastSeq && this.lastSeq - seq <= 5) {
        return;
      }
      this.lastSeq = seq;
    }
    const prevX = this.targetPos.x;
    const prevZ = this.targetPos.z;
    const nowMs = performance.now();
    const packetDt = Math.max(0.02, Math.min(0.4, (nowMs - this.lastPacketAtMs) / 1000));

    if (typeof x === 'number' && typeof z === 'number') {
      this.targetPos.set(x, typeof y === 'number' ? y : 0, z);
      if (animState === 'walk') {
        if (typeof vx === 'number' && typeof vz === 'number' && Number.isFinite(vx) && Number.isFinite(vz)) {
          this.targetVx = vx;
          this.targetVz = vz;
        } else {
          // Infer velocity cleanly when older clients or Firestore fallback omit vx/vz.
          this.targetVx = THREE.MathUtils.clamp((x - prevX) / packetDt, -5.0, 5.0);
          this.targetVz = THREE.MathUtils.clamp((z - prevZ) / packetDt, -5.0, 5.0);
        }
      } else {
        this.targetVx = 0;
        this.targetVz = 0;
      }
      this.lastPacketAtMs = nowMs;
    }
    if (typeof rotY === 'number') {
      this.targetRotY = rotY;
    }
    if (animState) {
      this.animState = animState;
      if (animState !== 'walk') {
        this.targetVx = 0;
        this.targetVz = 0;
      }
    }
    if (!this.isLocal && displayName && displayName !== this.displayName) {
      this.displayName = displayName;
      if (this.nameSprite) {
        this.root.remove(this.nameSprite);
        if (this.nameSprite.material.map) this.nameSprite.material.map.dispose();
        this.nameSprite.material.dispose();
      }
      this.nameSprite = createNameTagSprite(displayName, HUMAN_PRESETS[this.characterKey]?.topAccent);
      this.nameSprite.position.set(0, 2.02, 0);
      this.root.add(this.nameSprite);
    }
    const nextKey = normalizeHumanKey(characterKey);
    if (!this.isLocal && characterKey && nextKey !== this.characterKey && this.rig) {
      this.characterKey = nextKey;
      disposeObjectSubtree(this.modelContainer);
      this.modelContainer.clear();
      this.rig = buildHumanRig(nextKey);
      this.speakRingMat.color.setHex(this.rig.accentHex || 0x55e6e0);
      this.modelContainer.add(this.rig.hips);
      this._attemptGlbUpgrade();
    }
  }

  snapToTarget() {
    this.root.position.copy(this.targetPos);
    this.predictedTarget.copy(this.targetPos);
    this.root.rotation.y = this.targetRotY;
    this.visualGroundSpeed = 0;
  }

  update(dt, elapsedSec) {
    if (this.isLocal) return;

    const prevRootX = this.root.position.x;
    const prevRootZ = this.root.position.z;

    this.predictedTarget.copy(this.targetPos);
    if (this.animState === 'walk') {
      const ageSec = Math.min(0.14, Math.max(0, (performance.now() - this.lastPacketAtMs) / 1000));
      this.predictedTarget.x += this.targetVx * ageSec;
      this.predictedTarget.z += this.targetVz * ageSec;
    }

    const dx = this.predictedTarget.x - prevRootX;
    const dz = this.predictedTarget.z - prevRootZ;
    const dist = Math.hypot(dx, dz);

    if (dist > 4.5) {
      this.root.position.copy(this.targetPos);
      this.visualGroundSpeed = 0;
    } else {
      const smoothRate = this.animState === 'sit' ? 16.0 : (this.animState === 'walk' ? 18.0 : 14.0);
      const posAlpha = 1 - Math.exp(-smoothRate * dt);
      this.root.position.lerp(this.predictedTarget, posAlpha);
      if (dt > 0.0001) {
        const instSpeed = Math.hypot(
          this.root.position.x - prevRootX,
          this.root.position.z - prevRootZ,
        ) / dt;
        this.visualGroundSpeed = THREE.MathUtils.damp(this.visualGroundSpeed, instSpeed, 14.0, dt);
      }
    }

    let diff = this.targetRotY - this.root.rotation.y;
    while (diff > Math.PI) diff -= Math.PI * 2;
    while (diff < -Math.PI) diff += Math.PI * 2;
    this.root.rotation.y += diff * (1 - Math.exp(-18 * dt));

    if (this.isSpeaking) {
      const pulse = 0.65 + 0.35 * Math.sin(elapsedSec * 9.0);
      this.speakRingMat.opacity = pulse;
      const scale = 1.0 + 0.14 * Math.sin(elapsedSec * 9.0);
      this.speakRing.scale.set(scale, scale, 1);
    } else {
      this.speakRingMat.opacity = THREE.MathUtils.damp(this.speakRingMat.opacity, 0, 10, dt);
    }

    if (this.nameSprite) {
      const isSeated = this.animState === 'sit';
      this.nameSprite.position.y = THREE.MathUtils.damp(
        this.nameSprite.position.y,
        isSeated ? 1.66 : 2.02,
        10,
        dt,
      );
    }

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
    let targetAnkleLX = 0;
    let targetHipRX = 0;
    let targetKneeRX = 0.04;
    let targetAnkleRX = 0;

    const movingVisually =
      this.animState === 'walk' ||
      (this.animState === 'idle' && this.visualGroundSpeed > 0.35);

    if (movingVisually) {
      const strideRate = THREE.MathUtils.clamp(6.2 + this.visualGroundSpeed * 1.55, 6.5, 12.2);
      const strideStrength = THREE.MathUtils.clamp(this.visualGroundSpeed / 2.2, 0.35, 1.0);
      this.walkPhase += dt * strideRate;
      const swing = Math.sin(this.walkPhase) * strideStrength;
      const doubleStep = Math.abs(swing);
      const strideCos = Math.cos(this.walkPhase) * strideStrength;

      targetHipsX = swing * 0.026;
      targetHipsY = 0.855 + doubleStep * 0.056;
      targetHipsRotZ = -swing * 0.062;
      targetHipsRotY = swing * 0.105;
      targetTorsoX = 0.105 + doubleStep * 0.028;
      targetTorsoY = -swing * 0.135;
      targetTorsoZ = swing * 0.036;
      targetHeadX = -0.055 + Math.sin(this.walkPhase * 2) * 0.022;
      targetHeadY = swing * 0.05;

      targetHipLX = swing * 0.66;
      targetHipRX = -swing * 0.66;
      targetKneeLX = Math.max(0, -strideCos * 0.72) + Math.max(0, -swing * 0.36) + 0.08;
      targetKneeRX = Math.max(0, strideCos * 0.72) + Math.max(0, swing * 0.36) + 0.08;
      targetAnkleLX = THREE.MathUtils.clamp(-swing * 0.28 + strideCos * 0.18, -0.35, 0.35);
      targetAnkleRX = THREE.MathUtils.clamp(swing * 0.28 - strideCos * 0.18, -0.35, 0.35);

      targetShoulderLX = -swing * 0.58;
      targetShoulderRX = swing * 0.58;
      targetShoulderLZ = 0.095;
      targetShoulderRZ = -0.095;
      targetElbowLX = -0.36 - Math.max(0, -swing * 0.38);
      targetElbowRX = -0.36 - Math.max(0, swing * 0.38);
    } else if (this.animState === 'sit') {
      const breath = Math.sin(t * 1.55);
      const settle = Math.sin(t * 0.42);
      targetHipsY = 0.5 + breath * 0.006;
      targetHipsZ = -0.06;
      targetTorsoX = -0.10 + breath * 0.015;
      targetTorsoZ = settle * 0.018;
      targetHeadX = 0.04 + Math.sin(t * 0.85) * 0.025;
      targetHeadY = Math.sin(t * 0.45) * 0.10;
      targetHeadZ = Math.sin(t * 0.36) * 0.03;

      targetHipLX = -Math.PI / 2 + 0.06;
      targetHipRX = -Math.PI / 2 + 0.06;
      targetKneeLX = Math.PI / 2 - 0.16;
      targetKneeRX = Math.PI / 2 - 0.16;
      targetAnkleLX = 0.08;
      targetAnkleRX = 0.08;

      targetShoulderLX = -0.48 + breath * 0.012;
      targetShoulderRX = -0.48 + breath * 0.012;
      targetShoulderLZ = 0.20;
      targetShoulderRZ = -0.20;
      targetElbowLX = -0.84 + Math.sin(t * 0.9) * 0.05;
      targetElbowRX = -0.84 - Math.sin(t * 0.9) * 0.05;
    } else {
      const breath = Math.sin(t * 1.75);
      const sway = Math.sin(t * 0.58);
      targetHipsX = sway * 0.032;
      targetHipsY = 0.86 + breath * 0.016;
      targetHipsRotZ = -sway * 0.038;
      targetTorsoX = breath * 0.024;
      targetTorsoY = Math.sin(t * 0.42) * 0.055;
      targetTorsoZ = sway * 0.022;
      targetHeadX = Math.sin(t * 0.68) * 0.032;
      targetHeadY = Math.sin(t * 0.52) * 0.16;
      targetHeadZ = Math.sin(t * 0.38) * 0.04;

      targetShoulderLX = Math.sin(t * 1.25) * 0.05 - breath * 0.022;
      targetShoulderRX = -Math.sin(t * 1.25) * 0.05 - breath * 0.022;
      targetShoulderLZ = 0.085 + breath * 0.024;
      targetShoulderRZ = -0.085 - breath * 0.024;
      targetElbowLX = -0.26 + Math.sin(t * 1.4) * 0.048;
      targetElbowRX = -0.26 - Math.sin(t * 1.4) * 0.048;

      targetHipLX = Math.max(0, -sway * 0.06);
      targetHipRX = Math.max(0, sway * 0.06);
      targetKneeLX = Math.max(0, sway * 0.09) + 0.035;
      targetKneeRX = Math.max(0, -sway * 0.09) + 0.035;
      targetAnkleLX = -targetKneeLX * 0.3;
      targetAnkleRX = -targetKneeRX * 0.3;
    }

    if (this.isSpeaking) {
      targetHeadY += Math.sin(elapsedSec * 5.2) * 0.13;
      targetHeadX += Math.sin(elapsedSec * 8.1) * 0.06;
      targetTorsoX += 0.04 + Math.sin(elapsedSec * 4.0) * 0.026;
      targetShoulderLX -= 0.10 + Math.sin(elapsedSec * 5.0) * 0.06;
      targetShoulderRX -= 0.10 - Math.sin(elapsedSec * 5.0) * 0.06;
      targetElbowLX -= 0.22 + Math.sin(elapsedSec * 6.0) * 0.11;
      targetElbowRX -= 0.22 - Math.sin(elapsedSec * 6.0) * 0.11;
    }

    const blend = 12.0;
    r.hips.position.x = THREE.MathUtils.damp(r.hips.position.x, targetHipsX, blend, dt);
    r.hips.position.y = THREE.MathUtils.damp(r.hips.position.y, targetHipsY, blend, dt);
    r.hips.position.z = THREE.MathUtils.damp(r.hips.position.z, targetHipsZ, blend, dt);
    r.hips.rotation.y = THREE.MathUtils.damp(r.hips.rotation.y, targetHipsRotY, blend, dt);
    r.hips.rotation.z = THREE.MathUtils.damp(r.hips.rotation.z, targetHipsRotZ, blend, dt);

    r.torso.rotation.x = THREE.MathUtils.damp(r.torso.rotation.x, targetTorsoX, blend, dt);
    r.torso.rotation.y = THREE.MathUtils.damp(r.torso.rotation.y, targetTorsoY, blend, dt);
    r.torso.rotation.z = THREE.MathUtils.damp(r.torso.rotation.z, targetTorsoZ, blend, dt);

    r.head.rotation.x = THREE.MathUtils.damp(r.head.rotation.x, targetHeadX, 10.5, dt);
    r.head.rotation.y = THREE.MathUtils.damp(r.head.rotation.y, targetHeadY, 10.5, dt);
    r.head.rotation.z = THREE.MathUtils.damp(r.head.rotation.z, targetHeadZ, 10.5, dt);

    r.leftShoulder.rotation.x = THREE.MathUtils.damp(r.leftShoulder.rotation.x, targetShoulderLX, 13.5, dt);
    r.leftShoulder.rotation.z = THREE.MathUtils.damp(r.leftShoulder.rotation.z, targetShoulderLZ, 13.5, dt);
    r.leftElbow.rotation.x = THREE.MathUtils.damp(r.leftElbow.rotation.x, targetElbowLX, 13.5, dt);
    r.rightShoulder.rotation.x = THREE.MathUtils.damp(r.rightShoulder.rotation.x, targetShoulderRX, 13.5, dt);
    r.rightShoulder.rotation.z = THREE.MathUtils.damp(r.rightShoulder.rotation.z, targetShoulderRZ, 13.5, dt);
    r.rightElbow.rotation.x = THREE.MathUtils.damp(r.rightElbow.rotation.x, targetElbowRX, 13.5, dt);

    r.leftHip.rotation.x = THREE.MathUtils.damp(r.leftHip.rotation.x, targetHipLX, 13.5, dt);
    r.leftKnee.rotation.x = THREE.MathUtils.damp(r.leftKnee.rotation.x, targetKneeLX, 13.5, dt);
    if (r.leftAnkle) {
      r.leftAnkle.rotation.x = THREE.MathUtils.damp(r.leftAnkle.rotation.x, targetAnkleLX, 13.5, dt);
    }
    r.rightHip.rotation.x = THREE.MathUtils.damp(r.rightHip.rotation.x, targetHipRX, 13.5, dt);
    r.rightKnee.rotation.x = THREE.MathUtils.damp(r.rightKnee.rotation.x, targetKneeRX, 13.5, dt);
    if (r.rightAnkle) {
      r.rightAnkle.rotation.x = THREE.MathUtils.damp(r.rightAnkle.rotation.x, targetAnkleRX, 13.5, dt);
    }
  }

  dispose() {
    if (this.nameSprite) {
      if (this.nameSprite.material.map) this.nameSprite.material.map.dispose();
      this.nameSprite.material.dispose();
    }
    disposeObjectSubtree(this.modelContainer);
    this.speakRingMat.dispose();
  }
}
