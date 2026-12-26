import * as THREE from 'three';

export const ROOM_BOUNDS = Object.freeze({
  minX: -7.55,
  maxX: 7.55,
  minZ: -7.45,
  maxZ: 8.85,
  halfWidth: 8.5,
  halfDepth: 10.0,
  height: 6.4,
});

export const SEAT_LAYOUT = Object.freeze([
  { index: 0, x: -4.0, z: 0.45 },
  { index: 1, x: -2.0, z: 0.85 },
  { index: 2, x: 0.0, z: 1.0 },
  { index: 3, x: 2.0, z: 0.85 },
  { index: 4, x: 4.0, z: 0.45 },
]);

const SCREEN_CENTER = new THREE.Vector3(0, 3.35, -9.82);

function normalizeHexColor(raw) {
  const clean = String(raw || '').trim().replace(/^#/, '');
  return /^[0-9a-fA-F]{6}$/.test(clean) ? clean.toLowerCase() : '55e6e0';
}

function createContactShadowTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 64;
  canvas.height = 64;
  const ctx = canvas.getContext('2d');
  const grad = ctx.createRadialGradient(32, 32, 4, 32, 32, 30);
  grad.addColorStop(0, 'rgba(2, 4, 12, 0.58)');
  grad.addColorStop(0.55, 'rgba(2, 4, 12, 0.28)');
  grad.addColorStop(1, 'rgba(2, 4, 12, 0)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, 64, 64);

  const tex = new THREE.CanvasTexture(canvas);
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  return tex;
}

function createSoftGlowTexture(innerAlpha = 0.85) {
  const canvas = document.createElement('canvas');
  canvas.width = 64;
  canvas.height = 64;
  const ctx = canvas.getContext('2d');
  const grad = ctx.createRadialGradient(32, 32, 2, 32, 32, 31);
  grad.addColorStop(0, `rgba(255, 255, 255, ${innerAlpha})`);
  grad.addColorStop(0.35, `rgba(255, 255, 255, ${innerAlpha * 0.42})`);
  grad.addColorStop(0.7, `rgba(255, 255, 255, ${innerAlpha * 0.12})`);
  grad.addColorStop(1, 'rgba(255, 255, 255, 0)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, 64, 64);

  const tex = new THREE.CanvasTexture(canvas);
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  return tex;
}

function createFloorBounceTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 128;
  canvas.height = 128;
  const ctx = canvas.getContext('2d');
  const grad = ctx.createRadialGradient(64, 18, 6, 64, 34, 94);
  grad.addColorStop(0, 'rgba(255, 255, 255, 0.72)');
  grad.addColorStop(0.32, 'rgba(255, 255, 255, 0.34)');
  grad.addColorStop(0.68, 'rgba(255, 255, 255, 0.10)');
  grad.addColorStop(1, 'rgba(255, 255, 255, 0)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, 128, 128);

  const tex = new THREE.CanvasTexture(canvas);
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  return tex;
}

function createScreenStandbyTexture(statusText) {
  const canvas = document.createElement('canvas');
  canvas.width = 512;
  canvas.height = 208;
  const ctx = canvas.getContext('2d');

  const grad = ctx.createLinearGradient(0, 0, canvas.width, canvas.height);
  grad.addColorStop(0, '#070b1d');
  grad.addColorStop(0.5, '#13173a');
  grad.addColorStop(1, '#071426');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, canvas.width, canvas.height);

  // Subtle ambient screen glow circles
  const g1 = ctx.createRadialGradient(110, 64, 6, 110, 64, 140);
  g1.addColorStop(0, 'rgba(255, 79, 203, 0.20)');
  g1.addColorStop(1, 'rgba(255, 79, 203, 0)');
  ctx.fillStyle = g1;
  ctx.fillRect(0, 0, canvas.width, canvas.height);

  const g2 = ctx.createRadialGradient(402, 150, 6, 402, 150, 150);
  g2.addColorStop(0, 'rgba(85, 230, 224, 0.20)');
  g2.addColorStop(1, 'rgba(85, 230, 224, 0)');
  ctx.fillStyle = g2;
  ctx.fillRect(0, 0, canvas.width, canvas.height);

  ctx.strokeStyle = 'rgba(85, 230, 224, 0.44)';
  ctx.lineWidth = 2;
  ctx.strokeRect(10, 10, canvas.width - 20, canvas.height - 20);
  ctx.strokeStyle = 'rgba(255, 79, 203, 0.22)';
  ctx.lineWidth = 1;
  ctx.strokeRect(16, 16, canvas.width - 32, canvas.height - 32);

  const brandGrad = ctx.createLinearGradient(175, 0, 337, 0);
  brandGrad.addColorStop(0, '#ff4fcb');
  brandGrad.addColorStop(0.5, '#b45dff');
  brandGrad.addColorStop(1, '#55e6e0');
  ctx.fillStyle = brandGrad;
  ctx.font = '900 26px sans-serif';
  ctx.textAlign = 'center';
  ctx.fillText('ENANO SİNEMA', canvas.width / 2, 86);

  ctx.fillStyle = '#edf0ff';
  ctx.font = '600 13.5px sans-serif';
  ctx.fillText(statusText || 'Salon sahibi henüz bir video açmadı', canvas.width / 2, 120);

  ctx.fillStyle = 'rgba(183, 190, 215, 0.85)';
  ctx.font = '500 10.5px sans-serif';
  ctx.fillText('Perdeye bakıp Video butonunu kullanarak YouTube açabilirsiniz', canvas.width / 2, 146);

  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.generateMipmaps = false;
  texture.minFilter = THREE.LinearFilter;
  return texture;
}

function createFloorTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 256;
  canvas.height = 256;
  const ctx = canvas.getContext('2d');

  ctx.fillStyle = '#0f142b';
  ctx.fillRect(0, 0, 256, 256);

  // Subtle plush carpet tonal variation
  const tileGrad = ctx.createLinearGradient(0, 0, 256, 256);
  tileGrad.addColorStop(0, 'rgba(42, 54, 108, 0.18)');
  tileGrad.addColorStop(0.5, 'rgba(12, 16, 38, 0.10)');
  tileGrad.addColorStop(1, 'rgba(60, 44, 104, 0.16)');
  ctx.fillStyle = tileGrad;
  ctx.fillRect(0, 0, 256, 256);

  // Woven diamond carpet pattern with secondary highlight thread
  ctx.strokeStyle = 'rgba(124, 146, 228, 0.12)';
  ctx.lineWidth = 1.2;
  for (let i = -256; i <= 512; i += 32) {
    ctx.beginPath();
    ctx.moveTo(i, 0);
    ctx.lineTo(i + 256, 256);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(i, 256);
    ctx.lineTo(i + 256, 0);
    ctx.stroke();
  }
  ctx.strokeStyle = 'rgba(85, 230, 224, 0.05)';
  ctx.lineWidth = 1;
  for (let i = -256; i <= 512; i += 64) {
    ctx.beginPath();
    ctx.moveTo(i + 16, 0);
    ctx.lineTo(i + 272, 256);
    ctx.stroke();
  }

  // Tile seam & soft inner bevel
  ctx.strokeStyle = 'rgba(5, 7, 18, 0.45)';
  ctx.lineWidth = 2;
  ctx.strokeRect(0, 0, 256, 256);
  ctx.strokeStyle = 'rgba(85, 230, 224, 0.11)';
  ctx.lineWidth = 1;
  ctx.strokeRect(3, 3, 250, 250);

  // Micro fiber texture flecks for crisp close-up detail
  ctx.fillStyle = 'rgba(255, 255, 255, 0.045)';
  for (let y = 6; y < 256; y += 12) {
    for (let x = 6; x < 256; x += 12) {
      ctx.fillRect(x + ((y * 5) % 7), y, 2, 1);
    }
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(8, 10);
  return tex;
}

function createAisleTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 128;
  canvas.height = 128;
  const ctx = canvas.getContext('2d');

  const grad = ctx.createLinearGradient(0, 0, 128, 0);
  grad.addColorStop(0, '#22143d');
  grad.addColorStop(0.12, '#34184a');
  grad.addColorStop(0.5, '#3e1c57');
  grad.addColorStop(0.88, '#34184a');
  grad.addColorStop(1, '#22143d');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, 128, 128);

  // Woven runner piping lines
  ctx.fillStyle = 'rgba(85, 230, 224, 0.32)';
  ctx.fillRect(8, 0, 3, 128);
  ctx.fillRect(117, 0, 3, 128);

  ctx.strokeStyle = 'rgba(255, 118, 212, 0.14)';
  ctx.lineWidth = 1;
  for (let y = 0; y < 128; y += 16) {
    ctx.beginPath();
    ctx.moveTo(16, y);
    ctx.lineTo(64, y + 8);
    ctx.lineTo(112, y);
    ctx.stroke();
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(1, 6);
  return tex;
}

function createWallTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 256;
  canvas.height = 256;
  const ctx = canvas.getContext('2d');

  const baseGrad = ctx.createLinearGradient(0, 0, 0, 256);
  baseGrad.addColorStop(0, '#131834');
  baseGrad.addColorStop(0.58, '#1b2247');
  baseGrad.addColorStop(0.80, '#161b3a');
  baseGrad.addColorStop(1, '#0c1125');
  ctx.fillStyle = baseGrad;
  ctx.fillRect(0, 0, 256, 256);

  // Walnut-obsidian acoustic slats with subtle grain shading
  for (let x = 0; x < 256; x += 16) {
    ctx.fillStyle = x % 32 === 0 ? 'rgba(6, 8, 18, 0.34)' : 'rgba(9, 12, 26, 0.20)';
    ctx.fillRect(x, 0, 3, 256);
    ctx.fillStyle = 'rgba(138, 156, 232, 0.075)';
    ctx.fillRect(x + 3, 0, 2, 256);
    ctx.fillStyle = 'rgba(48, 36, 62, 0.14)';
    ctx.fillRect(x + 5, 0, 9, 256);
    ctx.fillStyle = 'rgba(255, 255, 255, 0.025)';
    ctx.fillRect(x + 8, (x * 7) % 120, 1, 90);
  }

  // Horizontal panel seams & beveled wainscot molding band
  ctx.fillStyle = 'rgba(7, 9, 20, 0.48)';
  ctx.fillRect(0, 124, 256, 4);
  ctx.fillStyle = 'rgba(135, 155, 235, 0.09)';
  ctx.fillRect(0, 128, 256, 2);

  ctx.fillStyle = 'rgba(7, 9, 20, 0.56)';
  ctx.fillRect(0, 204, 256, 7);
  ctx.fillStyle = 'rgba(85, 230, 224, 0.12)';
  ctx.fillRect(0, 211, 256, 2);
  ctx.fillStyle = 'rgba(120, 140, 225, 0.09)';
  ctx.fillRect(0, 213, 256, 3);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(5, 1);
  return tex;
}

function createCeilingTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 128;
  canvas.height = 128;
  const ctx = canvas.getContext('2d');

  ctx.fillStyle = '#0c1022';
  ctx.fillRect(0, 0, 128, 128);

  // Recessed ceiling coffer bevel + soft ambient gradient
  const cofGrad = ctx.createRadialGradient(64, 64, 10, 64, 64, 68);
  cofGrad.addColorStop(0, 'rgba(34, 44, 86, 0.25)');
  cofGrad.addColorStop(1, 'rgba(6, 8, 18, 0.55)');
  ctx.fillStyle = cofGrad;
  ctx.fillRect(10, 10, 108, 108);

  ctx.strokeStyle = 'rgba(54, 68, 126, 0.58)';
  ctx.lineWidth = 3;
  ctx.strokeRect(4, 4, 120, 120);
  ctx.strokeStyle = 'rgba(85, 230, 224, 0.08)';
  ctx.lineWidth = 1;
  ctx.strokeRect(11, 11, 106, 106);

  // Acoustic pinholes
  ctx.fillStyle = 'rgba(136, 154, 232, 0.08)';
  for (let y = 18; y < 114; y += 14) {
    for (let x = 18; x < 114; x += 14) {
      ctx.fillRect(x, y, 2, 2);
    }
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(6, 7);
  return tex;
}

function createVelvetSeatTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 128;
  canvas.height = 128;
  const ctx = canvas.getContext('2d');

  const seatGrad = ctx.createRadialGradient(64, 58, 8, 64, 64, 78);
  seatGrad.addColorStop(0, '#eef1ff');
  seatGrad.addColorStop(1, '#bcc5ec');
  ctx.fillStyle = seatGrad;
  ctx.fillRect(0, 0, 128, 128);

  // Quilted luxury theater stitching & button tufts
  ctx.strokeStyle = 'rgba(32, 38, 78, 0.34)';
  ctx.lineWidth = 2;
  for (let i = -128; i <= 256; i += 32) {
    ctx.beginPath();
    ctx.moveTo(i, 0);
    ctx.lineTo(i + 128, 128);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(i, 128);
    ctx.lineTo(i + 128, 0);
    ctx.stroke();
  }
  ctx.fillStyle = 'rgba(20, 24, 52, 0.38)';
  for (let y = 32; y <= 96; y += 32) {
    for (let x = 32; x <= 96; x += 32) {
      ctx.beginPath();
      ctx.arc(x, y, 3, 0, Math.PI * 2);
      ctx.fill();
    }
  }
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.34)';
  ctx.lineWidth = 3;
  ctx.strokeRect(5, 5, 118, 118);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  return tex;
}

function createStageWoodTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 128;
  canvas.height = 128;
  const ctx = canvas.getContext('2d');

  ctx.fillStyle = '#1b1e39';
  ctx.fillRect(0, 0, 128, 128);

  for (let y = 0; y < 128; y += 16) {
    const shade = y % 32 === 0 ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.18)';
    ctx.fillStyle = shade;
    ctx.fillRect(0, y, 128, 14);
    ctx.fillStyle = 'rgba(130, 110, 185, 0.06)';
    ctx.fillRect((y * 5) % 90, y + 4, 42, 2);
    ctx.fillStyle = 'rgba(0, 0, 0, 0.42)';
    ctx.fillRect(0, y + 14, 128, 2);
  }
  // Subtle vertical plank joints
  ctx.fillStyle = 'rgba(0, 0, 0, 0.32)';
  for (let y = 0; y < 128; y += 16) {
    const jx = ((y / 16) * 43 + 18) % 128;
    ctx.fillRect(jx, y, 2, 16);
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(5, 1);
  return tex;
}

function createExitSignTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 256;
  canvas.height = 64;
  const ctx = canvas.getContext('2d');

  ctx.fillStyle = '#130b20';
  ctx.fillRect(0, 0, 256, 64);
  ctx.strokeStyle = '#ff4fcb';
  ctx.lineWidth = 4;
  ctx.strokeRect(4, 4, 248, 56);

  ctx.fillStyle = '#ff8fe1';
  ctx.font = '900 28px sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText('ÇIKIŞ', 128, 33);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  return tex;
}

function createSeatNumberBadgeTexture(numLabel) {
  const canvas = document.createElement('canvas');
  canvas.width = 64;
  canvas.height = 64;
  const ctx = canvas.getContext('2d');
  ctx.clearRect(0, 0, 64, 64);

  ctx.beginPath();
  ctx.arc(32, 32, 25, 0, Math.PI * 2);
  ctx.fillStyle = '#0c1026';
  ctx.fill();
  ctx.lineWidth = 3;
  ctx.strokeStyle = '#55e6e0';
  ctx.stroke();

  ctx.fillStyle = '#f4f5ff';
  ctx.font = '800 26px sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(String(numLabel), 32, 33);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  return tex;
}

export function buildCinemaRoom(scene) {
  const roomGroup = new THREE.Group();
  roomGroup.name = 'CinemaRoom';
  scene.add(roomGroup);

  const { halfWidth, halfDepth, height } = ROOM_BOUNDS;
  const wallTex = createWallTexture();
  const floorTex = createFloorTexture();
  const ceilingTex = createCeilingTexture();
  const aisleTex = createAisleTexture();
  const stageTex = createStageWoodTexture();
  const velvetTex = createVelvetSeatTexture();
  const contactShadowTex = createContactShadowTexture();
  const softGlowTex = createSoftGlowTexture(0.72);
  const floorBounceTex = createFloorBounceTexture();

  const wallMat = new THREE.MeshLambertMaterial({ map: wallTex });
  const ceilingMat = new THREE.MeshLambertMaterial({ map: ceilingTex });
  const floorMat = new THREE.MeshLambertMaterial({ map: floorTex });
  const aisleMat = new THREE.MeshLambertMaterial({ map: aisleTex });

  // Ultra-cheap additive light-bounce reflection materials (0 real light cost)
  const sconceHaloMat = new THREE.MeshBasicMaterial({
    map: softGlowTex,
    color: 0xb45dff,
    transparent: true,
    opacity: 0.42,
    blending: THREE.AdditiveBlending,
    depthWrite: false,
  });
  const coveGlowMat = new THREE.MeshBasicMaterial({
    map: softGlowTex,
    color: 0x55e6e0,
    transparent: true,
    opacity: 0.34,
    blending: THREE.AdditiveBlending,
    depthWrite: false,
  });
  const floorBounceMat = new THREE.MeshBasicMaterial({
    map: floorBounceTex,
    color: 0x7c8cff,
    transparent: true,
    opacity: 0.28,
    blending: THREE.AdditiveBlending,
    depthWrite: false,
  });
  const screenHaloMat = new THREE.MeshBasicMaterial({
    map: softGlowTex,
    color: 0x6e85ff,
    transparent: true,
    opacity: 0.26,
    blending: THREE.AdditiveBlending,
    depthWrite: false,
  });

  // Floor
  const floor = new THREE.Mesh(
    new THREE.PlaneGeometry(halfWidth * 2, halfDepth * 2),
    floorMat,
  );
  floor.rotation.x = -Math.PI / 2;
  roomGroup.add(floor);

  // Center aisle luxury carpet runner leading toward seats
  const aisle = new THREE.Mesh(new THREE.PlaneGeometry(2.6, 15.6), aisleMat);
  aisle.rotation.x = -Math.PI / 2;
  aisle.position.set(0, 0.005, 1.2);
  roomGroup.add(aisle);

  // Ceiling (fully encloses top with coffered tile texture)
  const ceiling = new THREE.Mesh(
    new THREE.PlaneGeometry(halfWidth * 2, halfDepth * 2),
    ceilingMat,
  );
  ceiling.rotation.x = Math.PI / 2;
  ceiling.position.y = height;
  roomGroup.add(ceiling);

  // 4 Enclosed Walls (facing inward with acoustic textured panels)
  const frontWall = new THREE.Mesh(
    new THREE.PlaneGeometry(halfWidth * 2, height),
    wallMat,
  );
  frontWall.position.set(0, height / 2, -halfDepth);
  roomGroup.add(frontWall);

  const backWall = new THREE.Mesh(
    new THREE.PlaneGeometry(halfWidth * 2, height),
    wallMat,
  );
  backWall.rotation.y = Math.PI;
  backWall.position.set(0, height / 2, halfDepth);
  roomGroup.add(backWall);

  const leftWall = new THREE.Mesh(
    new THREE.PlaneGeometry(halfDepth * 2, height),
    wallMat,
  );
  leftWall.rotation.y = Math.PI / 2;
  leftWall.position.set(-halfWidth, height / 2, 0);
  roomGroup.add(leftWall);

  const rightWall = new THREE.Mesh(
    new THREE.PlaneGeometry(halfDepth * 2, height),
    wallMat,
  );
  rightWall.rotation.y = -Math.PI / 2;
  rightWall.position.set(halfWidth, height / 2, 0);
  roomGroup.add(rightWall);

  // Instanced acoustic ribs on left/right walls (1 draw call)
  const ribGeo = new THREE.BoxGeometry(0.16, height - 0.7, 0.32);
  const ribMat = new THREE.MeshLambertMaterial({ color: 0x1e254b });
  const ribCount = 12;
  const ribs = new THREE.InstancedMesh(ribGeo, ribMat, ribCount * 2);
  const dummy = new THREE.Object3D();
  let ribIdx = 0;
  for (let i = 0; i < ribCount; i++) {
    const z = -7.6 + i * 1.38;
    dummy.position.set(-halfWidth + 0.08, height / 2, z);
    dummy.updateMatrix();
    ribs.setMatrixAt(ribIdx++, dummy.matrix);

    dummy.position.set(halfWidth - 0.08, height / 2, z);
    dummy.updateMatrix();
    ribs.setMatrixAt(ribIdx++, dummy.matrix);
  }
  ribs.instanceMatrix.needsUpdate = true;
  roomGroup.add(ribs);

  // Controllable wall & ceiling lighting accent materials
  const primaryLightMat = new THREE.MeshBasicMaterial({ color: 0x55e6e0 });
  const secondaryLightMat = new THREE.MeshBasicMaterial({ color: 0xb45dff });
  const trimHighlightMat = new THREE.MeshBasicMaterial({ color: 0xff4fcb });
  const panelMat = new THREE.MeshBasicMaterial({ color: 0x596ec7 });

  // Architectural wall sconces along left/right walls (2 InstancedMesh calls)
  const sconceHousingMat = new THREE.MeshLambertMaterial({ color: 0x131730 });
  const sconceHousingGeo = new THREE.BoxGeometry(0.14, 0.92, 0.20);
  const sconceGlowGeo = new THREE.BoxGeometry(0.06, 0.76, 0.10);
  const sconceHousings = new THREE.InstancedMesh(sconceHousingGeo, sconceHousingMat, 6);
  const sconceGlows = new THREE.InstancedMesh(sconceGlowGeo, secondaryLightMat, 6);
  const sconceHaloGeo = new THREE.PlaneGeometry(1.9, 3.0);
  let sconceIdx = 0;
  for (const z of [-4.2, 0.8, 5.8]) {
    for (const side of [-1, 1]) {
      dummy.position.set(side * (halfWidth - 0.12), 2.85, z);
      dummy.updateMatrix();
      sconceHousings.setMatrixAt(sconceIdx, dummy.matrix);

      dummy.position.set(side * (halfWidth - 0.18), 2.85, z);
      dummy.updateMatrix();
      sconceGlows.setMatrixAt(sconceIdx, dummy.matrix);

      // Soft additive wall-wash halo behind each sconce
      const halo = new THREE.Mesh(sconceHaloGeo, sconceHaloMat);
      halo.position.set(side * (halfWidth - 0.04), 2.85, z);
      halo.rotation.y = side < 0 ? Math.PI / 2 : -Math.PI / 2;
      roomGroup.add(halo);
      sconceIdx++;
    }
  }
  sconceHousings.instanceMatrix.needsUpdate = true;
  sconceGlows.instanceMatrix.needsUpdate = true;
  roomGroup.add(sconceHousings);
  roomGroup.add(sconceGlows);

  const upperStripGeo = new THREE.BoxGeometry(0.05, 0.06, halfDepth * 1.85);
  const lowerStripGeo = new THREE.BoxGeometry(0.05, 0.04, halfDepth * 1.82);
  for (const side of [-1, 1]) {
    const x = side * (halfWidth - 0.16);
    const upperStrip = new THREE.Mesh(
      upperStripGeo,
      side < 0 ? trimHighlightMat : primaryLightMat,
    );
    upperStrip.position.set(x, 4.95, 0);
    roomGroup.add(upperStrip);

    const lowerStrip = new THREE.Mesh(lowerStripGeo, secondaryLightMat);
    lowerStrip.position.set(x, 0.38, 0);
    roomGroup.add(lowerStrip);
  }

  // Aisle LED floor step dots (InstancedMesh)
  const ledGeo = new THREE.BoxGeometry(0.14, 0.02, 0.24);
  const leds = new THREE.InstancedMesh(ledGeo, primaryLightMat, 14);
  let ledIdx = 0;
  for (let i = 0; i < 7; i++) {
    const z = -5.5 + i * 2.15;
    for (const side of [-1, 1]) {
      dummy.position.set(side * 1.32, 0.015, z);
      dummy.updateMatrix();
      leds.setMatrixAt(ledIdx++, dummy.matrix);
    }
  }
  leds.instanceMatrix.needsUpdate = true;
  roomGroup.add(leds);

  // Ceiling recessed light panels + trim frames
  const panelGeo = new THREE.BoxGeometry(2.8, 0.05, 0.45);
  const panelTrimGeo = new THREE.BoxGeometry(3.02, 0.08, 0.62);
  const panelTrimMat = new THREE.MeshLambertMaterial({ color: 0x1a2042 });
  const coveGlowGeo = new THREE.PlaneGeometry(5.6, 2.4);
  for (const z of [-4.2, 0.8, 5.8]) {
    const trim = new THREE.Mesh(panelTrimGeo, panelTrimMat);
    trim.position.set(0, height - 0.02, z);
    roomGroup.add(trim);

    const ceilingPanel = new THREE.Mesh(panelGeo, panelMat);
    ceilingPanel.position.set(0, height - 0.045, z);
    roomGroup.add(ceilingPanel);

    const coveGlow = new THREE.Mesh(coveGlowGeo, coveGlowMat);
    coveGlow.rotation.x = Math.PI / 2;
    coveGlow.position.set(0, height - 0.075, z);
    roomGroup.add(coveGlow);
  }

  // Rear exit door frame + paneled door + handle + backlit ÇIKIŞ sign
  const doorFrameMat = new THREE.MeshLambertMaterial({ color: 0x202854 });
  const doorFrame = new THREE.Mesh(
    new THREE.BoxGeometry(2.44, 3.12, 0.16),
    doorFrameMat,
  );
  doorFrame.position.set(0, 1.56, halfDepth - 0.06);
  roomGroup.add(doorFrame);

  const doorLeaf = new THREE.Mesh(
    new THREE.BoxGeometry(2.06, 2.86, 0.18),
    new THREE.MeshLambertMaterial({ map: stageTex, color: 0x8f9ad1 }),
  );
  doorLeaf.position.set(0, 1.44, halfDepth - 0.03);
  roomGroup.add(doorLeaf);

  const doorHandle = new THREE.Mesh(
    new THREE.BoxGeometry(0.24, 0.05, 0.08),
    new THREE.MeshLambertMaterial({ color: 0xcbd5f5 }),
  );
  doorHandle.position.set(-0.74, 1.28, halfDepth - 0.13);
  roomGroup.add(doorHandle);

  const exitSignMesh = new THREE.Mesh(
    new THREE.BoxGeometry(1.06, 0.28, 0.08),
    new THREE.MeshBasicMaterial({ map: createExitSignTexture() }),
  );
  exitSignMesh.position.set(0, 3.34, halfDepth - 0.08);
  roomGroup.add(exitSignMesh);

  // Wall light switch ("Şalter") on the rear wall opposite the cinema screen
  const switchGroup = new THREE.Group();
  switchGroup.position.set(2.05, 1.45, halfDepth - 0.08);
  roomGroup.add(switchGroup);

  const switchPlateMat = new THREE.MeshLambertMaterial({ color: 0x1a2245 });
  const switchBodyMat = new THREE.MeshLambertMaterial({ color: 0x2a3566 });
  const switchLedMat = new THREE.MeshBasicMaterial({ color: 0x55e6e0 });

  const switchPlate = new THREE.Mesh(
    new THREE.BoxGeometry(0.44, 0.64, 0.06),
    switchPlateMat,
  );
  switchGroup.add(switchPlate);

  const switchBezel = new THREE.Mesh(
    new THREE.BoxGeometry(0.32, 0.46, 0.04),
    switchBodyMat,
  );
  switchBezel.position.z = -0.025;
  switchGroup.add(switchBezel);

  const switchLed = new THREE.Mesh(
    new THREE.BoxGeometry(0.24, 0.05, 0.03),
    switchLedMat,
  );
  switchLed.position.set(0, 0.18, -0.045);
  switchGroup.add(switchLed);

  const switchLeverPivot = new THREE.Group();
  switchLeverPivot.position.set(0, -0.04, -0.045);
  switchLeverPivot.rotation.x = -0.38;
  switchGroup.add(switchLeverPivot);

  const switchRocker = new THREE.Mesh(
    new THREE.BoxGeometry(0.14, 0.22, 0.10),
    new THREE.MeshLambertMaterial({ color: 0xe3e9ff }),
  );
  switchRocker.position.set(0, 0, -0.035);
  switchLeverPivot.add(switchRocker);

  const switchRockerStrip = new THREE.Mesh(
    new THREE.BoxGeometry(0.11, 0.035, 0.025),
    switchLedMat,
  );
  switchRockerStrip.position.set(0, 0.055, -0.085);
  switchLeverPivot.add(switchRockerStrip);

  const switchHitMat = new THREE.MeshBasicMaterial({ visible: false });
  const switchHitMesh = new THREE.Mesh(
    new THREE.BoxGeometry(0.75, 0.92, 0.50),
    switchHitMat,
  );
  switchHitMesh.position.set(0, 0, -0.15);
  switchHitMesh.userData = {
    kind: 'light_switch',
    label: 'Işık Şalteri',
  };
  switchGroup.add(switchHitMesh);

  // Textured Cinema Stage + Flanking Line-Array Speaker Columns
  const stage = new THREE.Mesh(
    new THREE.BoxGeometry(15.4, 0.36, 2.2),
    new THREE.MeshLambertMaterial({ map: stageTex }),
  );
  stage.position.set(0, 0.18, -8.85);
  roomGroup.add(stage);

  const stageEdgeNeon = new THREE.Mesh(
    new THREE.BoxGeometry(15.4, 0.045, 0.06),
    primaryLightMat,
  );
  stageEdgeNeon.position.set(0, 0.36, -7.75);
  roomGroup.add(stageEdgeNeon);

  const speakerBodyMat = new THREE.MeshLambertMaterial({ color: 0x10142a });
  const speakerConeMat = new THREE.MeshLambertMaterial({ color: 0x22294e });
  const speakerBoxGeo = new THREE.BoxGeometry(0.72, 4.4, 0.56);
  const speakerRingGeo = new THREE.BoxGeometry(0.46, 0.46, 0.05);
  for (const side of [-1, 1]) {
    const sx = side * 7.28;
    const spk = new THREE.Mesh(speakerBoxGeo, speakerBodyMat);
    spk.position.set(sx, 2.55, -9.45);
    roomGroup.add(spk);

    for (const dy of [-1.25, 0.0, 1.25]) {
      const driver = new THREE.Mesh(speakerRingGeo, speakerConeMat);
      driver.position.set(sx, 2.55 + dy, -9.16);
      roomGroup.add(driver);
    }

    const spkStrip = new THREE.Mesh(
      new THREE.BoxGeometry(0.05, 4.1, 0.05),
      secondaryLightMat,
    );
    spkStrip.position.set(sx - side * 0.34, 2.55, -9.16);
    roomGroup.add(spkStrip);
  }

  // Giant cinema screen bezel + standby mesh
  const screenBezelMat = new THREE.MeshLambertMaterial({ color: 0x070a17 });
  const screenBezel = new THREE.Mesh(
    new THREE.BoxGeometry(13.5, 5.78, 0.22),
    screenBezelMat,
  );
  screenBezel.position.set(0, SCREEN_CENTER.y, -9.88);
  roomGroup.add(screenBezel);

  const screenTopRim = new THREE.Mesh(
    new THREE.BoxGeometry(13.52, 0.055, 0.06),
    primaryLightMat,
  );
  screenTopRim.position.set(0, SCREEN_CENTER.y + 2.9, -9.76);
  roomGroup.add(screenTopRim);

  const screenBottomRim = new THREE.Mesh(
    new THREE.BoxGeometry(13.52, 0.055, 0.06),
    secondaryLightMat,
  );
  screenBottomRim.position.set(0, SCREEN_CENTER.y - 2.9, -9.76);
  roomGroup.add(screenBottomRim);

  let lastStandbyText = 'Salon sahibi henüz bir video açmadı';
  const standbyTexture = createScreenStandbyTexture(lastStandbyText);
  const screenSurfaceMat = new THREE.MeshBasicMaterial({ map: standbyTexture });
  const screenMesh = new THREE.Mesh(
    new THREE.PlaneGeometry(12.8, 5.2),
    screenSurfaceMat,
  );
  screenMesh.position.copy(SCREEN_CENTER);
  screenMesh.userData = {
    kind: 'screen',
    label: 'Sinema Perdesi',
  };
  roomGroup.add(screenMesh);

  // Screen ambient bounce light + lightweight additive wall halo & floor reflection
  const screenHalo = new THREE.Mesh(new THREE.PlaneGeometry(16.6, 7.6), screenHaloMat);
  screenHalo.position.set(0, SCREEN_CENTER.y, -9.96);
  roomGroup.add(screenHalo);

  const floorBounce = new THREE.Mesh(new THREE.PlaneGeometry(15.2, 9.8), floorBounceMat);
  floorBounce.rotation.x = -Math.PI / 2;
  floorBounce.position.set(0, 0.012, -3.2);
  roomGroup.add(floorBounce);

  const screenLight = new THREE.PointLight(0x7c8cff, 2.25, 19, 1.45);
  screenLight.position.set(0, 3.6, -7.4);
  roomGroup.add(screenLight);

  // Shared geometries & static materials across all 5 quilted VIP cinema seats
  const pedestalGeo = new THREE.CylinderGeometry(0.24, 0.34, 0.34, 14);
  const baseRingGeo = new THREE.TorusGeometry(0.35, 0.02, 6, 18);
  const cushionGeo = new THREE.BoxGeometry(0.86, 0.16, 0.72);
  const backrestGeo = new THREE.BoxGeometry(0.86, 0.92, 0.18);
  const headrestGeo = new THREE.BoxGeometry(0.56, 0.22, 0.14);
  const armGeo = new THREE.BoxGeometry(0.11, 0.11, 0.62);
  const postGeo = new THREE.BoxGeometry(0.08, 0.28, 0.12);
  const numPlateGeo = new THREE.PlaneGeometry(0.26, 0.26);
  const shadowQuadGeo = new THREE.PlaneGeometry(1.35, 1.25);
  const hitGeo = new THREE.BoxGeometry(1.06, 1.45, 0.96);

  const pedestalMat = new THREE.MeshLambertMaterial({ color: 0x0e1228 });
  const headrestMat = new THREE.MeshLambertMaterial({ map: velvetTex, color: 0x2c3670 });
  const armMat = new THREE.MeshLambertMaterial({ color: 0x121736 });
  const seatShadowMat = new THREE.MeshBasicMaterial({
    map: contactShadowTex,
    transparent: true,
    depthWrite: false,
  });
  const hitInvisibleMat = new THREE.MeshBasicMaterial({ visible: false });

  const seats = [];
  const colliders = [];

  for (const spec of SEAT_LAYOUT) {
    const rotY = Math.atan2(SCREEN_CENTER.x - spec.x, SCREEN_CENTER.z - spec.z);
    const seatGroup = new THREE.Group();
    seatGroup.position.set(spec.x, 0, spec.z);
    seatGroup.rotation.y = rotY;
    roomGroup.add(seatGroup);

    const cushionMat = new THREE.MeshLambertMaterial({
      map: velvetTex,
      color: 0x222c5c,
    });
    const trimMat = new THREE.MeshBasicMaterial({ color: 0x5c4bb8 });

    // Baked contact shadow disc under seat (0 lighting cost, anchors seat visually)
    const seatShadow = new THREE.Mesh(shadowQuadGeo, seatShadowMat);
    seatShadow.rotation.x = -Math.PI / 2;
    seatShadow.position.y = 0.008;
    seatGroup.add(seatShadow);

    const pedestal = new THREE.Mesh(pedestalGeo, pedestalMat);
    pedestal.position.y = 0.17;
    seatGroup.add(pedestal);

    const baseRing = new THREE.Mesh(baseRingGeo, trimMat);
    baseRing.rotation.x = Math.PI / 2;
    baseRing.position.y = 0.02;
    seatGroup.add(baseRing);

    const cushion = new THREE.Mesh(cushionGeo, cushionMat);
    cushion.position.set(0, 0.38, 0.04);
    seatGroup.add(cushion);

    const backrest = new THREE.Mesh(backrestGeo, cushionMat);
    backrest.position.set(0, 0.86, -0.32);
    backrest.rotation.x = -0.1;
    seatGroup.add(backrest);

    const headrest = new THREE.Mesh(headrestGeo, headrestMat);
    headrest.position.set(0, 1.38, -0.36);
    seatGroup.add(headrest);

    for (const side of [-1, 1]) {
      const arm = new THREE.Mesh(armGeo, armMat);
      arm.position.set(side * 0.46, 0.62, -0.02);
      seatGroup.add(arm);

      const post = new THREE.Mesh(postGeo, armMat);
      post.position.set(side * 0.46, 0.46, -0.2);
      seatGroup.add(post);
    }

    const numMat = new THREE.MeshBasicMaterial({
      map: createSeatNumberBadgeTexture(spec.index + 1),
      transparent: true,
    });
    const numPlate = new THREE.Mesh(numPlateGeo, numMat);
    numPlate.position.set(0, 0.22, 0.42);
    seatGroup.add(numPlate);

    const hitMesh = new THREE.Mesh(hitGeo, hitInvisibleMat);
    hitMesh.position.set(0, 0.75, 0);
    hitMesh.userData = {
      kind: 'seat',
      seatIndex: spec.index,
    };
    seatGroup.add(hitMesh);

    const forwardX = Math.sin(rotY);
    const forwardZ = Math.cos(rotY);

    seats.push({
      index: spec.index,
      group: seatGroup,
      hitMesh,
      cushionMat,
      trimMat,
      posX: spec.x,
      posZ: spec.z,
      rotY,
      sitX: spec.x + forwardX * 0.04,
      sitY: 0.46,
      sitZ: spec.z + forwardZ * 0.04,
      eyeX: spec.x + forwardX * 0.08,
      eyeY: 1.24,
      eyeZ: spec.z + forwardZ * 0.08,
      ownerUid: null,
      targeted: false,
    });

    colliders.push({
      minX: spec.x - 0.68,
      maxX: spec.x + 0.68,
      minZ: spec.z - 0.68,
      maxZ: spec.z + 0.68,
    });
  }

  function refreshSeatVisuals() {
    for (const seat of seats) {
      if (seat.ownerUid) {
        seat.cushionMat.color.setHex(0x3a2154);
        seat.cushionMat.emissive.setHex(0x280c24);
        seat.trimMat.color.setHex(0xff4fcb);
      } else if (seat.targeted) {
        seat.cushionMat.color.setHex(0x224c70);
        seat.cushionMat.emissive.setHex(0x104554);
        seat.trimMat.color.setHex(0x55e6e0);
      } else {
        seat.cushionMat.color.setHex(0x222c5c);
        seat.cushionMat.emissive.setHex(0x000000);
        seat.trimMat.color.setHex(0x5c4bb8);
      }
    }
  }

  function setSeatOwners(seatOwnersMap) {
    for (const seat of seats) {
      const uid = seatOwnersMap ? seatOwnersMap[String(seat.index)] : null;
      seat.ownerUid = typeof uid === 'string' && uid.length > 0 ? uid : null;
    }
    refreshSeatVisuals();
  }

  function setTargetedSeat(seatIndex) {
    let changed = false;
    for (const seat of seats) {
      const next = seat.index === seatIndex;
      if (seat.targeted !== next) {
        seat.targeted = next;
        changed = true;
      }
    }
    if (changed) refreshSeatVisuals();
  }

  let switchTargeted = false;
  function setTargetedSwitch(targeted) {
    const next = Boolean(targeted);
    if (switchTargeted === next) return;
    switchTargeted = next;
    switchBodyMat.color.setHex(next ? 0x3b5c98 : 0x2a3566);
  }

  const tmpColor = new THREE.Color();
  const softWhite = new THREE.Color(0xffffff);
  const softIndigo = new THREE.Color(0x6e85ff);
  const darkPanelBase = new THREE.Color(0x131830);

  let currentLightsOn = true;
  let currentBrightness = 0.85;
  let currentHasVideo = false;

  function refreshBounceReflections() {
    if (currentHasVideo) {
      floorBounceMat.color.setHex(0x9fb8ff);
      floorBounceMat.opacity = currentLightsOn ? 0.24 : 0.42;
      screenHaloMat.color.setHex(0x88a8ff);
      screenHaloMat.opacity = currentLightsOn ? 0.22 : 0.36;
    } else {
      floorBounceMat.color.copy(tmpColor).lerp(softIndigo, 0.5);
      floorBounceMat.opacity = currentLightsOn ? 0.14 + 0.12 * currentBrightness : 0.16;
      screenHaloMat.color.copy(tmpColor).lerp(softIndigo, 0.45);
      screenHaloMat.opacity = currentLightsOn ? 0.16 + 0.14 * currentBrightness : 0.18;
    }
  }

  function setLighting(lighting, sceneLights) {
    const lightsOn = lighting ? lighting.lightsOn !== false : true;
    const cleanHex = normalizeHexColor(lighting && lighting.lightColor);
    const brightness = lighting && typeof lighting.lightBrightness === 'number'
      ? THREE.MathUtils.clamp(lighting.lightBrightness, 0.15, 1.0)
      : 0.85;

    currentLightsOn = lightsOn;
    currentBrightness = brightness;
    tmpColor.setHex(parseInt(cleanHex, 16));
    switchLeverPivot.rotation.x = lightsOn ? -0.38 : 0.38;

    const hemi = sceneLights && sceneLights.hemiLight;
    const overhead = sceneLights && sceneLights.overheadLight;

    if (lightsOn) {
      primaryLightMat.color.copy(tmpColor).multiplyScalar(0.45 + 0.55 * brightness);
      secondaryLightMat.color.copy(tmpColor).lerp(softIndigo, 0.45).multiplyScalar(0.38 + 0.5 * brightness);
      trimHighlightMat.color.copy(tmpColor).lerp(softWhite, 0.2).multiplyScalar(0.42 + 0.5 * brightness);
      panelMat.color.copy(darkPanelBase).lerp(tmpColor, 0.25 + 0.65 * brightness);
      switchLedMat.color.copy(tmpColor);

      sconceHaloMat.color.copy(tmpColor).lerp(softIndigo, 0.35);
      sconceHaloMat.opacity = 0.16 + brightness * 0.38;
      coveGlowMat.color.copy(tmpColor).lerp(softWhite, 0.18);
      coveGlowMat.opacity = 0.12 + brightness * 0.32;

      if (overhead) {
        overhead.color.copy(tmpColor).lerp(softWhite, 0.35);
        overhead.intensity = 0.38 + brightness * 0.95;
      }
      if (hemi) {
        hemi.color.copy(tmpColor).lerp(softIndigo, 0.45);
        hemi.intensity = 0.40 + brightness * 0.58;
      }
    } else {
      primaryLightMat.color.setHex(0x11172a);
      secondaryLightMat.color.setHex(0x0f1426);
      trimHighlightMat.color.setHex(0x15182d);
      panelMat.color.setHex(0x0b0e1e);
      switchLedMat.color.copy(tmpColor).multiplyScalar(0.5);

      sconceHaloMat.opacity = 0.04;
      coveGlowMat.opacity = 0.02;

      if (overhead) {
        overhead.intensity = 0.06;
      }
      if (hemi) {
        hemi.color.setHex(0x3a4880);
        hemi.intensity = 0.18;
      }
    }
    refreshBounceReflections();
  }

  function setScreenActive(hasVideo, messageText) {
    currentHasVideo = Boolean(hasVideo);
    if (currentHasVideo) {
      screenLight.color.setHex(0xa8bfff);
      screenLight.intensity = 2.8;
    } else {
      screenLight.color.setHex(0x7c8cff);
      screenLight.intensity = 2.1;
      if (messageText && messageText !== lastStandbyText) {
        lastStandbyText = messageText;
        const nextTex = createScreenStandbyTexture(messageText);
        if (screenSurfaceMat.map) {
          screenSurfaceMat.map.dispose();
        }
        screenSurfaceMat.map = nextTex;
        screenSurfaceMat.needsUpdate = true;
      }
    }
    refreshBounceReflections();
  }

  function clampPlayerPosition(x, z, radius = 0.38) {
    let nx = THREE.MathUtils.clamp(x, ROOM_BOUNDS.minX, ROOM_BOUNDS.maxX);
    let nz = THREE.MathUtils.clamp(z, ROOM_BOUNDS.minZ, ROOM_BOUNDS.maxZ);

    for (const box of colliders) {
      const minX = box.minX - radius;
      const maxX = box.maxX + radius;
      const minZ = box.minZ - radius;
      const maxZ = box.maxZ + radius;
      if (nx > minX && nx < maxX && nz > minZ && nz < maxZ) {
        const dLeft = Math.abs(nx - minX);
        const dRight = Math.abs(maxX - nx);
        const dTop = Math.abs(nz - minZ);
        const dBottom = Math.abs(maxZ - nz);
        const minDist = Math.min(dLeft, dRight, dTop, dBottom);
        if (minDist === dLeft) nx = minX;
        else if (minDist === dRight) nx = maxX;
        else if (minDist === dTop) nz = minZ;
        else nz = maxZ;
      }
    }

    return {
      x: THREE.MathUtils.clamp(nx, ROOM_BOUNDS.minX, ROOM_BOUNDS.maxX),
      z: THREE.MathUtils.clamp(nz, ROOM_BOUNDS.minZ, ROOM_BOUNDS.maxZ),
    };
  }

  return {
    screenMesh,
    switchHitMesh,
    screenCenter: SCREEN_CENTER,
    seats,
    interactables: [screenMesh, switchHitMesh, ...seats.map((s) => s.hitMesh)],
    setSeatOwners,
    setTargetedSeat,
    setTargetedSwitch,
    setLighting,
    setScreenActive,
    clampPlayerPosition,
  };
}
