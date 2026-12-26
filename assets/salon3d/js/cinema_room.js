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

function createScreenStandbyTexture(statusText) {
  const canvas = document.createElement('canvas');
  canvas.width = 1024;
  canvas.height = 416;
  const ctx = canvas.getContext('2d');

  const grad = ctx.createLinearGradient(0, 0, canvas.width, canvas.height);
  grad.addColorStop(0, '#090d22');
  grad.addColorStop(0.5, '#121534');
  grad.addColorStop(1, '#081326');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, canvas.width, canvas.height);

  // Subtle ambient radial glows on standby screen
  const pinkGlow = ctx.createRadialGradient(220, 120, 10, 220, 120, 260);
  pinkGlow.addColorStop(0, 'rgba(255, 79, 203, 0.22)');
  pinkGlow.addColorStop(1, 'rgba(255, 79, 203, 0)');
  ctx.fillStyle = pinkGlow;
  ctx.fillRect(0, 0, canvas.width, canvas.height);

  const cyanGlow = ctx.createRadialGradient(800, 300, 10, 800, 300, 280);
  cyanGlow.addColorStop(0, 'rgba(85, 230, 224, 0.22)');
  cyanGlow.addColorStop(1, 'rgba(85, 230, 224, 0)');
  ctx.fillStyle = cyanGlow;
  ctx.fillRect(0, 0, canvas.width, canvas.height);

  // Frame border
  ctx.strokeStyle = 'rgba(85, 230, 224, 0.35)';
  ctx.lineWidth = 3;
  ctx.strokeRect(18, 18, canvas.width - 36, canvas.height - 36);

  // ENANO wordmark
  const brandGrad = ctx.createLinearGradient(380, 0, 644, 0);
  brandGrad.addColorStop(0, '#ff4fcb');
  brandGrad.addColorStop(0.5, '#b45dff');
  brandGrad.addColorStop(1, '#55e6e0');
  ctx.fillStyle = brandGrad;
  ctx.font = '900 44px sans-serif';
  ctx.textAlign = 'center';
  ctx.fillText('ENANO SİNEMA', canvas.width / 2, 168);

  ctx.fillStyle = '#e6e9f8';
  ctx.font = '600 25px sans-serif';
  ctx.fillText(statusText || 'Salon sahibi henüz bir video açmadı', canvas.width / 2, 232);

  ctx.fillStyle = 'rgba(183, 190, 215, 0.8)';
  ctx.font = '500 18px sans-serif';
  ctx.fillText('Ekrana bakıp Video butonunu kullanarak YouTube bağlantısı açabilirsiniz', canvas.width / 2, 278);

  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = 4;
  return texture;
}

function createFloorTexture() {
  const canvas = document.createElement('canvas');
  canvas.width = 256;
  canvas.height = 256;
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = '#090c1b';
  ctx.fillRect(0, 0, 256, 256);

  ctx.strokeStyle = 'rgba(85, 230, 224, 0.06)';
  ctx.lineWidth = 1;
  for (let i = 0; i <= 256; i += 32) {
    ctx.beginPath();
    ctx.moveTo(i, 0);
    ctx.lineTo(i, 256);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(0, i);
    ctx.lineTo(256, i);
    ctx.stroke();
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(9, 10);
  return tex;
}

function createSeatNumberBadgeTexture(numLabel) {
  const canvas = document.createElement('canvas');
  canvas.width = 96;
  canvas.height = 96;
  const ctx = canvas.getContext('2d');
  ctx.clearRect(0, 0, 96, 96);

  ctx.beginPath();
  ctx.arc(48, 48, 38, 0, Math.PI * 2);
  ctx.fillStyle = '#0c1026';
  ctx.fill();
  ctx.lineWidth = 4;
  ctx.strokeStyle = '#55e6e0';
  ctx.stroke();

  ctx.fillStyle = '#f4f5ff';
  ctx.font = '800 40px sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(String(numLabel), 48, 50);

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

export function buildCinemaRoom(scene) {
  const roomGroup = new THREE.Group();
  roomGroup.name = 'CinemaRoom';
  scene.add(roomGroup);

  const { halfWidth, halfDepth, height } = ROOM_BOUNDS;
  const wallMat = new THREE.MeshStandardMaterial({
    color: 0x0d1124,
    roughness: 0.86,
    metalness: 0.14,
  });
  const ceilingMat = new THREE.MeshStandardMaterial({
    color: 0x080a18,
    roughness: 0.92,
    metalness: 0.08,
  });
  const floorMat = new THREE.MeshStandardMaterial({
    map: createFloorTexture(),
    roughness: 0.42,
    metalness: 0.25,
  });

  // Floor
  const floor = new THREE.Mesh(
    new THREE.PlaneGeometry(halfWidth * 2, halfDepth * 2),
    floorMat,
  );
  floor.rotation.x = -Math.PI / 2;
  floor.receiveShadow = true;
  roomGroup.add(floor);

  // Center aisle glowing carpet strip leading toward seats
  const aisleMat = new THREE.MeshStandardMaterial({
    color: 0x131937,
    roughness: 0.55,
    metalness: 0.18,
  });
  const aisle = new THREE.Mesh(new THREE.PlaneGeometry(2.6, 15.6), aisleMat);
  aisle.rotation.x = -Math.PI / 2;
  aisle.position.set(0, 0.004, 1.2);
  roomGroup.add(aisle);

  // Ceiling (fully encloses top)
  const ceiling = new THREE.Mesh(
    new THREE.PlaneGeometry(halfWidth * 2, halfDepth * 2),
    ceilingMat,
  );
  ceiling.rotation.x = Math.PI / 2;
  ceiling.position.y = height;
  roomGroup.add(ceiling);

  // 4 Enclosed Walls (facing inward)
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

  // Instanced acoustic ribs on left/right walls + rear wall trim
  const ribGeo = new THREE.BoxGeometry(0.14, height - 0.8, 0.34);
  const ribMat = new THREE.MeshStandardMaterial({
    color: 0x151a38,
    roughness: 0.72,
    metalness: 0.25,
  });
  const ribCount = 16;
  const ribs = new THREE.InstancedMesh(ribGeo, ribMat, ribCount * 2);
  const dummy = new THREE.Object3D();
  let ribIdx = 0;
  for (let i = 0; i < ribCount; i++) {
    const z = -8.2 + i * 1.1;
    dummy.position.set(-halfWidth + 0.08, height / 2, z);
    dummy.updateMatrix();
    ribs.setMatrixAt(ribIdx++, dummy.matrix);

    dummy.position.set(halfWidth - 0.08, height / 2, z);
    dummy.updateMatrix();
    ribs.setMatrixAt(ribIdx++, dummy.matrix);
  }
  ribs.instanceMatrix.needsUpdate = true;
  roomGroup.add(ribs);

  // Neon strips along left/right walls & ceiling cove (purple -> cyan)
  const cyanNeonMat = new THREE.MeshBasicMaterial({ color: 0x55e6e0 });
  const violetNeonMat = new THREE.MeshBasicMaterial({ color: 0xb45dff });
  const pinkNeonMat = new THREE.MeshBasicMaterial({ color: 0xff4fcb });

  for (const side of [-1, 1]) {
    const x = side * (halfWidth - 0.16);
    const upperStrip = new THREE.Mesh(
      new THREE.BoxGeometry(0.05, 0.06, halfDepth * 1.85),
      side < 0 ? pinkNeonMat : cyanNeonMat,
    );
    upperStrip.position.set(x, 4.95, 0);
    roomGroup.add(upperStrip);

    const lowerStrip = new THREE.Mesh(
      new THREE.BoxGeometry(0.05, 0.04, halfDepth * 1.82),
      violetNeonMat,
    );
    lowerStrip.position.set(x, 0.38, 0);
    roomGroup.add(lowerStrip);
  }

  // Aisle LED floor step dots (InstancedMesh)
  const ledGeo = new THREE.BoxGeometry(0.14, 0.02, 0.24);
  const leds = new THREE.InstancedMesh(ledGeo, cyanNeonMat, 14);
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

  // Ceiling recessed light panels
  const panelGeo = new THREE.BoxGeometry(2.8, 0.06, 0.45);
  const panelMat = new THREE.MeshBasicMaterial({ color: 0x4b5ca8 });
  for (const z of [-4.2, 0.8, 5.8]) {
    const ceilingPanel = new THREE.Mesh(panelGeo, panelMat);
    ceilingPanel.position.set(0, height - 0.03, z);
    roomGroup.add(ceilingPanel);
  }

  // Rear exit door frame + neon arch
  const doorFrame = new THREE.Mesh(
    new THREE.BoxGeometry(2.4, 3.1, 0.16),
    new THREE.MeshStandardMaterial({ color: 0x161b3a, roughness: 0.55, metalness: 0.35 }),
  );
  doorFrame.position.set(0, 1.55, halfDepth - 0.06);
  roomGroup.add(doorFrame);

  const doorLeaf = new THREE.Mesh(
    new THREE.BoxGeometry(2.05, 2.85, 0.18),
    new THREE.MeshStandardMaterial({ color: 0x0b0e20, roughness: 0.72, metalness: 0.2 }),
  );
  doorLeaf.position.set(0, 1.44, halfDepth - 0.03);
  roomGroup.add(doorLeaf);

  const exitSign = new THREE.Mesh(new THREE.BoxGeometry(0.9, 0.18, 0.08), pinkNeonMat);
  exitSign.position.set(0, 3.28, halfDepth - 0.08);
  roomGroup.add(exitSign);

  // Front cinema stage riser
  const stage = new THREE.Mesh(
    new THREE.BoxGeometry(14.8, 0.34, 2.1),
    new THREE.MeshStandardMaterial({ color: 0x11152f, roughness: 0.65, metalness: 0.22 }),
  );
  stage.position.set(0, 0.17, -8.9);
  stage.receiveShadow = true;
  roomGroup.add(stage);

  const stageEdgeNeon = new THREE.Mesh(
    new THREE.BoxGeometry(14.8, 0.04, 0.05),
    cyanNeonMat,
  );
  stageEdgeNeon.position.set(0, 0.34, -7.85);
  roomGroup.add(stageEdgeNeon);

  // Giant cinema screen bezel + standby mesh
  const screenBezelMat = new THREE.MeshStandardMaterial({
    color: 0x060812,
    roughness: 0.48,
    metalness: 0.45,
  });
  const screenBezel = new THREE.Mesh(
    new THREE.BoxGeometry(13.45, 5.75, 0.22),
    screenBezelMat,
  );
  screenBezel.position.set(0, SCREEN_CENTER.y, -9.88);
  roomGroup.add(screenBezel);

  const screenTopRim = new THREE.Mesh(
    new THREE.BoxGeometry(13.48, 0.05, 0.06),
    cyanNeonMat,
  );
  screenTopRim.position.set(0, SCREEN_CENTER.y + 2.88, -9.76);
  roomGroup.add(screenTopRim);

  const screenBottomRim = new THREE.Mesh(
    new THREE.BoxGeometry(13.48, 0.05, 0.06),
    violetNeonMat,
  );
  screenBottomRim.position.set(0, SCREEN_CENTER.y - 2.88, -9.76);
  roomGroup.add(screenBottomRim);

  const standbyTexture = createScreenStandbyTexture();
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

  // Screen ambient bounce light
  const screenLight = new THREE.PointLight(0x7c8cff, 2.2, 18, 1.5);
  screenLight.position.set(0, 3.6, -7.4);
  roomGroup.add(screenLight);

  // Build 5 curved center cinema seats (seatIndex: 0..4)
  const seats = [];
  const colliders = [];

  for (const spec of SEAT_LAYOUT) {
    const rotY = Math.atan2(SCREEN_CENTER.x - spec.x, SCREEN_CENTER.z - spec.z);
    const seatGroup = new THREE.Group();
    seatGroup.position.set(spec.x, 0, spec.z);
    seatGroup.rotation.y = rotY;
    roomGroup.add(seatGroup);

    const cushionMat = new THREE.MeshStandardMaterial({
      color: 0x1a2146,
      roughness: 0.72,
      metalness: 0.14,
    });
    const trimMat = new THREE.MeshBasicMaterial({ color: 0x5c4bb8 });

    // Pedestal & illuminated ring
    const pedestal = new THREE.Mesh(
      new THREE.CylinderGeometry(0.24, 0.34, 0.34, 18),
      new THREE.MeshStandardMaterial({ color: 0x0e1228, roughness: 0.45, metalness: 0.5 }),
    );
    pedestal.position.y = 0.17;
    seatGroup.add(pedestal);

    const baseRing = new THREE.Mesh(
      new THREE.TorusGeometry(0.35, 0.02, 8, 24),
      trimMat,
    );
    baseRing.rotation.x = Math.PI / 2;
    baseRing.position.y = 0.02;
    seatGroup.add(baseRing);

    // Seat cushion (top at y = 0.46)
    const cushion = new THREE.Mesh(
      new THREE.BoxGeometry(0.86, 0.16, 0.72),
      cushionMat,
    );
    cushion.position.set(0, 0.38, 0.04);
    cushion.castShadow = true;
    cushion.receiveShadow = true;
    seatGroup.add(cushion);

    // Backrest (on -Z side of local seat so +Z faces screen)
    const backrest = new THREE.Mesh(
      new THREE.BoxGeometry(0.86, 0.92, 0.18),
      cushionMat,
    );
    backrest.position.set(0, 0.86, -0.32);
    backrest.rotation.x = -0.1;
    backrest.castShadow = true;
    seatGroup.add(backrest);

    const headrest = new THREE.Mesh(
      new THREE.BoxGeometry(0.56, 0.22, 0.14),
      new THREE.MeshStandardMaterial({ color: 0x242c5c, roughness: 0.65, metalness: 0.2 }),
    );
    headrest.position.set(0, 1.38, -0.36);
    seatGroup.add(headrest);

    // Left/right armrests
    const armMat = new THREE.MeshStandardMaterial({ color: 0x11152e, roughness: 0.5, metalness: 0.35 });
    for (const side of [-1, 1]) {
      const arm = new THREE.Mesh(new THREE.BoxGeometry(0.11, 0.11, 0.62), armMat);
      arm.position.set(side * 0.46, 0.62, -0.02);
      seatGroup.add(arm);

      const post = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.28, 0.12), armMat);
      post.position.set(side * 0.46, 0.46, -0.2);
      seatGroup.add(post);
    }

    // Glowing seat number plate (1..5) at front base
    const numMat = new THREE.MeshBasicMaterial({
      map: createSeatNumberBadgeTexture(spec.index + 1),
      transparent: true,
    });
    const numPlate = new THREE.Mesh(new THREE.PlaneGeometry(0.26, 0.26), numMat);
    numPlate.position.set(0, 0.22, 0.42);
    seatGroup.add(numPlate);

    // Raycast collider covering seat volume
    const hitMesh = new THREE.Mesh(
      new THREE.BoxGeometry(1.06, 1.45, 0.96),
      new THREE.MeshBasicMaterial({ visible: false }),
    );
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
        seat.cushionMat.color.setHex(0x2a183b);
        seat.cushionMat.emissive.setHex(0x3a0f2e);
        seat.trimMat.color.setHex(0xff4fcb);
      } else if (seat.targeted) {
        seat.cushionMat.color.setHex(0x1b3754);
        seat.cushionMat.emissive.setHex(0x144e5e);
        seat.trimMat.color.setHex(0x55e6e0);
      } else {
        seat.cushionMat.color.setHex(0x1a2146);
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

  function setScreenActive(hasVideo, messageText) {
    if (hasVideo) {
      screenLight.color.setHex(0xa8bfff);
      screenLight.intensity = 2.8;
    } else {
      screenLight.color.setHex(0x7c8cff);
      screenLight.intensity = 2.0;
      if (messageText) {
        const nextTex = createScreenStandbyTexture(messageText);
        if (screenSurfaceMat.map) {
          screenSurfaceMat.map.dispose();
        }
        screenSurfaceMat.map = nextTex;
        screenSurfaceMat.needsUpdate = true;
      }
    }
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
    screenCenter: SCREEN_CENTER,
    seats,
    interactables: [screenMesh, ...seats.map((s) => s.hitMesh)],
    setSeatOwners,
    setTargetedSeat,
    setScreenActive,
    clampPlayerPosition,
  };
}
