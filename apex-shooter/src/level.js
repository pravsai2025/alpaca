import * as THREE from '../lib/three.module.js';

function canvasTexture(size, draw) {
  const c = document.createElement('canvas');
  c.width = c.height = size;
  draw(c.getContext('2d'), size);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.anisotropy = 8;
  return t;
}

function speckle(g, size, count, alpha) {
  for (let i = 0; i < count; i++) {
    const v = Math.random() < 0.5 ? 0 : 255;
    g.fillStyle = `rgba(${v},${v},${v},${Math.random() * alpha})`;
    g.fillRect(Math.random() * size, Math.random() * size, 2, 2);
  }
}

const floorTexture = () => canvasTexture(512, (g, s) => {
  g.fillStyle = '#262b35';
  g.fillRect(0, 0, s, s);
  speckle(g, s, 4000, 0.08);
  g.strokeStyle = '#3d4657';
  g.lineWidth = 4;
  g.strokeRect(0, 0, s, s);
  g.strokeStyle = 'rgba(80,95,120,0.35)';
  g.lineWidth = 2;
  g.beginPath();
  g.moveTo(s / 2, 0); g.lineTo(s / 2, s);
  g.moveTo(0, s / 2); g.lineTo(s, s / 2);
  g.stroke();
});

const crateTexture = () => canvasTexture(256, (g, s) => {
  g.fillStyle = '#6b4a2b';
  g.fillRect(0, 0, s, s);
  for (let y = 0; y < s; y += 32) {
    g.fillStyle = (y / 32) % 2 ? '#634427' : '#704e2e';
    g.fillRect(0, y, s, 30);
  }
  speckle(g, s, 1500, 0.15);
  g.strokeStyle = '#3b2714';
  g.lineWidth = 18;
  g.strokeRect(9, 9, s - 18, s - 18);
  g.lineWidth = 14;
  g.beginPath();
  g.moveTo(18, 18); g.lineTo(s - 18, s - 18);
  g.stroke();
});

const panelTexture = () => canvasTexture(256, (g, s) => {
  g.fillStyle = '#3a404c';
  g.fillRect(0, 0, s, s);
  speckle(g, s, 2500, 0.1);
  g.strokeStyle = '#272b33';
  g.lineWidth = 6;
  g.strokeRect(3, 3, s - 6, s - 6);
  g.fillStyle = '#5a6272';
  for (const [x, y] of [[20, 20], [s - 20, 20], [20, s - 20], [s - 20, s - 20]]) {
    g.beginPath();
    g.arc(x, y, 6, 0, Math.PI * 2);
    g.fill();
  }
});

export function buildLevel(scene) {
  const HALF = 40;
  const colliders = [];
  const solids = [];

  scene.background = new THREE.Color(0x0a0e18);
  scene.fog = new THREE.Fog(0x0a0e18, 35, 110);

  scene.add(new THREE.HemisphereLight(0x9bb8ff, 0x2a2a38, 1.5));
  const sun = new THREE.DirectionalLight(0xffe0b5, 2.2);
  sun.position.set(30, 50, 20);
  sun.castShadow = true;
  sun.shadow.mapSize.set(2048, 2048);
  Object.assign(sun.shadow.camera, { left: -50, right: 50, top: 50, bottom: -50, near: 1, far: 150 });
  sun.shadow.bias = -0.0005;
  scene.add(sun);

  // Floor
  const floorTex = floorTexture();
  floorTex.repeat.set(HALF / 2, HALF / 2);
  const floor = new THREE.Mesh(
    new THREE.PlaneGeometry(HALF * 2, HALF * 2),
    new THREE.MeshStandardMaterial({ map: floorTex, roughness: 0.9, metalness: 0.1 }),
  );
  floor.rotation.x = -Math.PI / 2;
  floor.receiveShadow = true;
  scene.add(floor);
  solids.push(floor);

  const panelTex = panelTexture();
  const panelMat = (u, v) => {
    const t = panelTex.clone();
    t.repeat.set(Math.max(1, u), Math.max(1, v));
    t.needsUpdate = true;
    return new THREE.MeshStandardMaterial({ map: t, roughness: 0.75, metalness: 0.35 });
  };
  const crateMat = new THREE.MeshStandardMaterial({ map: crateTexture(), roughness: 0.85 });
  const neonCyan = new THREE.MeshStandardMaterial({ color: 0x00e5ff, emissive: 0x00e5ff, emissiveIntensity: 2 });
  const neonPink = new THREE.MeshStandardMaterial({ color: 0xff2fa0, emissive: 0xff2fa0, emissiveIntensity: 2 });

  const addBox = (x, z, w, h, d, mat, y = 0, solid = true) => {
    const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), mat);
    m.position.set(x, y + h / 2, z);
    m.castShadow = m.receiveShadow = solid;
    scene.add(m);
    if (solid) {
      solids.push(m);
      colliders.push(new THREE.Box3().setFromObject(m));
    }
    return m;
  };

  // Perimeter walls with neon trim
  const WH = 6, WT = 1, L = HALF * 2 + WT * 2;
  addBox(0, -HALF - WT / 2, L, WH, WT, panelMat(L / 4, WH / 4));
  addBox(0, HALF + WT / 2, L, WH, WT, panelMat(L / 4, WH / 4));
  addBox(-HALF - WT / 2, 0, WT, WH, HALF * 2, panelMat(HALF / 2, WH / 4));
  addBox(HALF + WT / 2, 0, WT, WH, HALF * 2, panelMat(HALF / 2, WH / 4));
  addBox(0, -HALF + 0.05, HALF * 2, 0.15, 0.1, neonCyan, WH - 0.5, false);
  addBox(0, HALF - 0.05, HALF * 2, 0.15, 0.1, neonCyan, WH - 0.5, false);
  addBox(-HALF + 0.05, 0, 0.1, 0.15, HALF * 2, neonCyan, WH - 0.5, false);
  addBox(HALF - 0.05, 0, 0.1, 0.15, HALF * 2, neonCyan, WH - 0.5, false);

  // Central platform
  addBox(0, 0, 8, 1, 8, panelMat(2, 1));
  addBox(0, 0, 8.1, 0.08, 8.1, neonPink, 0.8, false);

  // Pillars with glowing bands
  for (const [x, z] of [[14, 14], [-14, 14], [14, -14], [-14, -14]]) {
    addBox(x, z, 2.5, 8, 2.5, panelMat(1, 3));
    addBox(x, z, 2.6, 0.15, 2.6, neonCyan, 3, false);
    addBox(x, z, 2.6, 0.15, 2.6, neonPink, 6, false);
  }

  // Low cover walls (jumpable)
  addBox(0, -20, 10, 1.3, 1, panelMat(3, 1));
  addBox(0, 20, 10, 1.3, 1, panelMat(3, 1));
  addBox(-20, 0, 1, 1.3, 10, panelMat(3, 1));
  addBox(20, 0, 1, 1.3, 10, panelMat(3, 1));

  // Tall cover walls
  addBox(12, -27, 7, 3.5, 1, panelMat(2, 1));
  addBox(-12, 27, 7, 3.5, 1, panelMat(2, 1));
  addBox(27, 12, 1, 3.5, 7, panelMat(2, 1));
  addBox(-27, -12, 1, 3.5, 7, panelMat(2, 1));

  // Crates: [x, z, y]
  const C = 1.4;
  const crates = [
    [6, -8], [7.4, -8], [6.7, -8, C],
    [-7, 9], [-7, 10.4],
    [24, 24], [25.4, 22.6], [-24, -24], [-25.4, -22.6],
    [-24, 24], [24, -24], [24, -24, C],
    [10, 30], [-10, -30], [30, -8], [-30, 8],
    [-6, -14], [6, 14], [16, -4], [-16, 4],
  ];
  for (const [x, z, y = 0] of crates) addBox(x, z, C, C, C, crateMat, y);

  // Starfield
  const starPos = new Float32Array(1500 * 3);
  for (let i = 0; i < 1500; i++) {
    const v = new THREE.Vector3().randomDirection().multiplyScalar(150);
    v.y = Math.abs(v.y) + 10;
    v.toArray(starPos, i * 3);
  }
  const starGeo = new THREE.BufferGeometry();
  starGeo.setAttribute('position', new THREE.BufferAttribute(starPos, 3));
  scene.add(new THREE.Points(starGeo, new THREE.PointsMaterial({
    color: 0xffffff, size: 1.5, sizeAttenuation: false, fog: false,
  })));

  const spawnPoints = [
    [-34, -34], [34, -34], [-34, 34], [34, 34],
    [0, -35], [0, 35], [-35, 0], [35, 0],
  ].map(([x, z]) => new THREE.Vector3(x, 0, z));

  return { colliders, solids, spawnPoints, half: HALF };
}
