import * as THREE from '../lib/three.module.js';

let glowTex = null;
export function glowTexture() {
  if (glowTex) return glowTex;
  const c = document.createElement('canvas');
  c.width = c.height = 64;
  const g = c.getContext('2d');
  const grad = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  grad.addColorStop(0, 'rgba(255,255,255,1)');
  grad.addColorStop(0.3, 'rgba(255,255,255,0.6)');
  grad.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 64, 64);
  glowTex = new THREE.CanvasTexture(c);
  return glowTex;
}

const MAX_PARTICLES = 2000;

export class Effects {
  constructor(scene) {
    this.scene = scene;
    this.particles = [];
    this.positions = new Float32Array(MAX_PARTICLES * 3);
    this.colors = new Float32Array(MAX_PARTICLES * 3);
    this.geo = new THREE.BufferGeometry();
    this.geo.setAttribute('position', new THREE.BufferAttribute(this.positions, 3).setUsage(THREE.DynamicDrawUsage));
    this.geo.setAttribute('color', new THREE.BufferAttribute(this.colors, 3).setUsage(THREE.DynamicDrawUsage));
    this.geo.setDrawRange(0, 0);
    this.points = new THREE.Points(this.geo, new THREE.PointsMaterial({
      size: 0.14, map: glowTexture(), vertexColors: true, transparent: true,
      depthWrite: false, blending: THREE.AdditiveBlending,
    }));
    this.points.frustumCulled = false;
    scene.add(this.points);

    this.tracers = [];
    this.tracerGeo = new THREE.BoxGeometry(1, 1, 1).translate(0, 0, 0.5);
    this.rings = [];
    this.ringGeo = new THREE.RingGeometry(0.6, 0.85, 40).rotateX(-Math.PI / 2);
  }

  spawn(pos, count, color, speed, life, { gravity = 9, up = 0.5, dir = null } = {}) {
    const col = new THREE.Color(color);
    for (let i = 0; i < count && this.particles.length < MAX_PARTICLES; i++) {
      const v = new THREE.Vector3().randomDirection().multiplyScalar(speed * (0.3 + Math.random() * 0.7));
      v.y += up * speed;
      if (dir) v.addScaledVector(dir, speed);
      const l = life * (0.5 + Math.random() * 0.5);
      this.particles.push({ p: pos.clone(), v, life: l, max: l, col, gravity });
    }
  }

  impact(point, normal) {
    this.spawn(point, 8, 0xffc060, 3, 0.35, { dir: normal, up: 0.2 });
    this.spawn(point, 3, 0x9aa4b8, 1, 0.5, { dir: normal, gravity: 1, up: 0.3 });
  }

  enemyHit(point, color) {
    this.spawn(point, 10, color, 4, 0.4, { up: 0.3 });
  }

  burst(pos, color) {
    this.spawn(pos, 70, color, 7, 0.9, { up: 0.4 });
    this.spawn(pos, 30, 0xffffff, 4, 0.5, { up: 0.3 });
  }

  tracer(from, to, color = 0xffe9a8) {
    const len = from.distanceTo(to);
    if (len < 0.5) return;
    const mat = new THREE.MeshBasicMaterial({
      color, transparent: true, opacity: 0.85, depthWrite: false, blending: THREE.AdditiveBlending,
    });
    const m = new THREE.Mesh(this.tracerGeo, mat);
    m.position.copy(from);
    m.lookAt(to);
    m.scale.set(0.025, 0.025, len);
    this.scene.add(m);
    this.tracers.push({ m, life: 0.06, max: 0.06 });
  }

  ring(pos, color) {
    const mat = new THREE.MeshBasicMaterial({
      color, transparent: true, side: THREE.DoubleSide, depthWrite: false, blending: THREE.AdditiveBlending,
    });
    const m = new THREE.Mesh(this.ringGeo, mat);
    m.position.set(pos.x, 0.05, pos.z);
    this.scene.add(m);
    this.rings.push({ m, life: 0.8, max: 0.8 });
    this.spawn(new THREE.Vector3(pos.x, 0.2, pos.z), 40, color, 2, 0.8, { up: 3, gravity: -2 });
  }

  update(dt) {
    const ps = this.particles;
    for (let i = ps.length - 1; i >= 0; i--) {
      const p = ps[i];
      p.life -= dt;
      if (p.life <= 0) { ps[i] = ps[ps.length - 1]; ps.pop(); continue; }
      p.v.y -= p.gravity * dt;
      p.p.addScaledVector(p.v, dt);
      if (p.p.y < 0.02) { p.p.y = 0.02; p.v.y *= -0.3; p.v.x *= 0.7; p.v.z *= 0.7; }
    }
    for (let i = 0; i < ps.length; i++) {
      const p = ps[i], f = p.life / p.max;
      p.p.toArray(this.positions, i * 3);
      this.colors[i * 3] = p.col.r * f;
      this.colors[i * 3 + 1] = p.col.g * f;
      this.colors[i * 3 + 2] = p.col.b * f;
    }
    this.geo.setDrawRange(0, ps.length);
    this.geo.attributes.position.needsUpdate = true;
    this.geo.attributes.color.needsUpdate = true;

    this.fade(this.tracers, dt, (t, f) => { t.m.material.opacity = 0.85 * f; });
    this.fade(this.rings, dt, (r, f) => {
      r.m.material.opacity = f;
      r.m.scale.setScalar(1 + (1 - f) * 2.5);
    });
  }

  fade(list, dt, apply) {
    for (let i = list.length - 1; i >= 0; i--) {
      const o = list[i];
      o.life -= dt;
      if (o.life <= 0) {
        this.scene.remove(o.m);
        o.m.material.dispose();
        list.splice(i, 1);
      } else {
        apply(o, o.life / o.max);
      }
    }
  }

  clear() {
    this.particles.length = 0;
    this.fade(this.tracers, Infinity, () => {});
    this.fade(this.rings, Infinity, () => {});
  }
}
