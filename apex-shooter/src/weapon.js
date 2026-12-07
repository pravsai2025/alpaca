import * as THREE from '../lib/three.module.js';
import { glowTexture } from './effects.js';

export const WEAPONS = [
  {
    name: 'VX-9 PULSE RIFLE', sound: 'rifle', auto: true, fireDelay: 0.095, mag: 30, reload: 1.5,
    damage: 24, headMult: 2.2, pellets: 1, spread: 0.008, moveSpread: 0.03, bloom: 0.006, bloomMax: 0.04,
    recoil: 0.011, range: 150, falloffStart: 150,
  },
  {
    name: 'BREACHER SHOTGUN', sound: 'shotgun', auto: false, fireDelay: 0.8, mag: 6, reload: 2.0,
    damage: 15, headMult: 1.6, pellets: 9, spread: 0.065, moveSpread: 0.02, bloom: 0, bloomMax: 0,
    recoil: 0.05, range: 45, falloffStart: 10,
  },
];

const HIP = new THREE.Vector3(0.15, -0.14, -0.32);
const ADS = new THREE.Vector3(0, -0.052, -0.24);
const VM_SCALE = 0.5;

function m(color, extra = {}) {
  return new THREE.MeshStandardMaterial({ color, roughness: 0.55, metalness: 0.25, ...extra });
}

function part(group, geo, mat, x, y, z, rx = 0) {
  const mesh = new THREE.Mesh(geo, mat);
  mesh.position.set(x, y, z);
  mesh.rotation.x = rx;
  group.add(mesh);
  return mesh;
}

const cyl = (r, len) => new THREE.CylinderGeometry(r, r, len, 12).rotateX(Math.PI / 2);

function buildRifle() {
  const g = new THREE.Group();
  const dark = m(0x2c323d), mid = m(0x5a6475);
  const glow = m(0x00d9ff, { emissive: 0x00b8ff, emissiveIntensity: 2 });
  part(g, new THREE.BoxGeometry(0.08, 0.1, 0.5), mid, 0, 0, 0);
  part(g, new THREE.BoxGeometry(0.075, 0.07, 0.36), dark, 0, 0.005, -0.42);
  part(g, cyl(0.013, 0.3), dark, 0, 0.02, -0.7);
  part(g, cyl(0.024, 0.07), mid, 0, 0.02, -0.86);
  part(g, new THREE.BoxGeometry(0.05, 0.17, 0.08), dark, 0, -0.12, -0.08, 0.2);
  part(g, new THREE.BoxGeometry(0.05, 0.13, 0.06), dark, 0, -0.1, 0.14, -0.3);
  part(g, new THREE.BoxGeometry(0.06, 0.09, 0.22), mid, 0, -0.01, 0.34);
  part(g, new THREE.BoxGeometry(0.03, 0.04, 0.14), dark, 0, 0.07, -0.05);
  part(g, new THREE.BoxGeometry(0.008, 0.02, 0.008), glow, 0, 0.098, -0.11);
  part(g, new THREE.BoxGeometry(0.084, 0.012, 0.32), glow, 0, -0.02, -0.08);
  g.userData.muzzle = new THREE.Vector3(0, 0.02, -0.9);
  return g;
}

function buildShotgun() {
  const g = new THREE.Group();
  const dark = m(0x3a332c), steel = m(0x7a808a);
  const glow = m(0xff7a1a, { emissive: 0xff5a00, emissiveIntensity: 2 });
  part(g, new THREE.BoxGeometry(0.1, 0.12, 0.42), steel, 0, 0, 0);
  part(g, cyl(0.026, 0.55), dark, 0, 0.03, -0.45);
  part(g, cyl(0.022, 0.5), steel, 0, -0.025, -0.42);
  part(g, new THREE.BoxGeometry(0.09, 0.07, 0.18), dark, 0, -0.03, -0.38);
  part(g, new THREE.BoxGeometry(0.06, 0.14, 0.07), dark, 0, -0.11, 0.12, -0.35);
  part(g, new THREE.BoxGeometry(0.07, 0.1, 0.26), dark, 0, -0.03, 0.33);
  part(g, new THREE.BoxGeometry(0.03, 0.03, 0.1), steel, 0, 0.075, -0.02);
  part(g, new THREE.BoxGeometry(0.008, 0.02, 0.008), glow, 0, 0.098, -0.06);
  part(g, new THREE.BoxGeometry(0.104, 0.015, 0.2), glow, 0, 0.02, 0.02);
  g.userData.muzzle = new THREE.Vector3(0, 0.03, -0.74);
  return g;
}

function buildFlash() {
  const mat = new THREE.MeshBasicMaterial({
    map: glowTexture(), color: 0xffc45a, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide,
  });
  const g = new THREE.Group();
  const a = new THREE.Mesh(new THREE.PlaneGeometry(0.35, 0.35), mat);
  const b = new THREE.Mesh(new THREE.PlaneGeometry(0.12, 0.5), mat);
  b.rotation.x = Math.PI / 2;
  const c = new THREE.Mesh(new THREE.PlaneGeometry(0.5, 0.12), mat);
  c.rotation.y = Math.PI / 2;
  g.add(a, b, c);
  g.visible = false;
  return g;
}

export class WeaponSystem {
  constructor({ camera, level, enemies, effects, sound, hud }) {
    Object.assign(this, { camera, level, enemies, effects, sound, hud });

    // The gun is drawn in its own scene so it never clips into walls.
    this.vmScene = new THREE.Scene();
    this.vmCamera = new THREE.PerspectiveCamera(60, camera.aspect, 0.01, 10);
    this.vmScene.add(new THREE.HemisphereLight(0xb8ccff, 0x303040, 1.6));
    const key = new THREE.DirectionalLight(0xffe8c8, 2.2);
    key.position.set(1, 2, 1);
    this.vmScene.add(key);

    this.holder = new THREE.Group();
    this.holder.scale.setScalar(VM_SCALE);
    this.vmScene.add(this.holder);
    this.models = [buildRifle(), buildShotgun()];
    for (const mdl of this.models) this.holder.add(mdl);
    this.flash = buildFlash();
    this.flashLight = new THREE.PointLight(0xffaa55, 0, 14, 2);
    this.flashLight.position.set(0.2, -0.1, -0.8);
    camera.add(this.flashLight);

    this.raycaster = new THREE.Raycaster();
    this.sway = new THREE.Vector2();
    this.reset();
  }

  get w() { return WEAPONS[this.current]; }
  get model() { return this.models[this.current]; }

  reset() {
    this.ammo = WEAPONS.map((w) => w.mag);
    this.current = 0;
    this.cooldown = 0;
    this.reloading = 0;
    this.switching = 0;
    this.kick = 0;
    this.bloom = 0;
    this.aim = 0;
    this.flashT = 0;
    this.camera.fov = 75;
    this.camera.updateProjectionMatrix();
    this.showModel();
    this.syncHud();
  }

  showModel() {
    this.models.forEach((mdl, i) => { mdl.visible = i === this.current; });
    this.model.add(this.flash);
    this.flash.position.copy(this.model.userData.muzzle);
  }

  syncHud() {
    this.hud.setAmmo(this.ammo[this.current], this.w.mag, this.w.name, this.reloading > 0, this.current);
  }

  switchTo(i) {
    if (i === this.current || i < 0 || i >= WEAPONS.length) return;
    this.current = i;
    this.reloading = 0;
    this.switching = 0.35;
    this.bloom = 0;
    this.showModel();
    this.sound.swap();
    this.syncHud();
  }

  startReload() {
    if (this.reloading > 0 || this.switching > 0 || this.ammo[this.current] === this.w.mag) return;
    this.reloading = this.w.reload;
    this.sound.reload(this.w.reload);
    this.syncHud();
  }

  spread(player) {
    const w = this.w;
    const moving = Math.min(1, player.speed / 6);
    const air = player.onGround ? 0 : 0.03;
    return (w.spread + moving * w.moveSpread + this.bloom + air) * (1 - this.aim * 0.7);
  }

  get aiming() { return this.aim > 0.5; }

  update(dt, input, player, active) {
    if (active) {
      if (input.wasPressed('Digit1')) this.switchTo(0);
      if (input.wasPressed('Digit2')) this.switchTo(1);
      if (input.wheel) this.switchTo((this.current + 1) % WEAPONS.length);
      if (input.wasPressed('KeyR')) this.startReload();
    }

    const wantAim = active && input.rightDown && this.reloading <= 0 && this.switching <= 0;
    this.aim += ((wantAim ? 1 : 0) - this.aim) * Math.min(1, dt * 12);

    this.cooldown -= dt;
    if (this.switching > 0) this.switching -= dt;
    if (this.reloading > 0) {
      this.reloading -= dt;
      if (this.reloading <= 0) {
        this.ammo[this.current] = this.w.mag;
        this.syncHud();
      }
    }

    const trigger = this.w.auto ? input.mouseDown : input.mousePressed;
    if (active && trigger && this.cooldown <= 0 && this.reloading <= 0 && this.switching <= 0) {
      if (this.ammo[this.current] > 0) this.fire(player);
      else {
        this.sound.empty();
        this.cooldown = 0.25;
        this.startReload();
      }
    }
    if (!input.mouseDown) this.bloom = Math.max(0, this.bloom - dt * 0.12);

    // Zoom
    const fov = 75 - this.aim * 20;
    if (Math.abs(this.camera.fov - fov) > 0.01) {
      this.camera.fov = fov;
      this.camera.updateProjectionMatrix();
    }

    // Viewmodel animation
    this.kick = Math.max(0, this.kick - dt * (this.w.auto ? 14 : 5));
    this.sway.x += (THREE.MathUtils.clamp(-input.dx * 0.0004, -0.04, 0.04) - this.sway.x) * Math.min(1, dt * 8);
    this.sway.y += (THREE.MathUtils.clamp(input.dy * 0.0004, -0.04, 0.04) - this.sway.y) * Math.min(1, dt * 8);
    const h = this.holder;
    h.position.lerpVectors(HIP, ADS, this.aim);
    const swayK = 1 - this.aim * 0.8;
    h.position.x += this.sway.x * swayK + Math.cos(player.bobT * 0.5) * player.bob * 0.4 * swayK;
    h.position.y += this.sway.y * swayK + player.bob * 0.5 * swayK;
    h.position.z += this.kick * (this.w.auto ? 0.025 : 0.07);
    h.rotation.set(this.kick * (this.w.auto ? 0.04 : 0.25), this.sway.x * 2, 0);
    if (player.sprinting && this.aim < 0.1) {
      h.rotation.y += 0.5;
      h.rotation.x -= 0.15;
      h.position.x -= 0.05;
    }
    if (this.reloading > 0) {
      const t = 1 - this.reloading / this.w.reload;
      const dip = Math.sin(t * Math.PI);
      h.rotation.x -= dip * 0.6;
      h.rotation.z += dip * 0.4;
      h.position.y -= dip * 0.1;
    }
    if (this.switching > 0) h.position.y -= (this.switching / 0.35) * 0.3;

    this.flashT -= dt;
    this.flash.visible = this.flashT > 0;
    this.flashLight.intensity = this.flashT > 0 ? 40 : 0;

    this.hud.setCrosshair(this.spread(player), this.aim);
  }

  fire(player) {
    const w = this.w;
    this.ammo[this.current]--;
    this.cooldown = w.fireDelay;
    this.kick = 1;
    this.flashT = 0.05;
    this.flash.rotation.z = Math.random() * Math.PI;
    this.sound.shoot(w.sound);

    const cam = this.camera;
    cam.updateMatrixWorld();
    this.holder.updateMatrixWorld();
    const origin = cam.getWorldPosition(new THREE.Vector3());
    // Muzzle: viewmodel-space point mapped into the world camera's space.
    const muzzle = cam.localToWorld(this.model.localToWorld(this.model.userData.muzzle.clone()));
    const targets = this.enemies.hitMeshes.concat(this.level.solids);
    const spread = this.spread(player);
    const damage = new Map();

    for (let i = 0; i < w.pellets; i++) {
      const a = Math.random() * Math.PI * 2, r = Math.sqrt(Math.random()) * spread;
      const dir = new THREE.Vector3(Math.cos(a) * r, Math.sin(a) * r, -1).normalize().applyQuaternion(cam.quaternion);
      this.raycaster.set(origin, dir);
      this.raycaster.far = w.range;
      const hit = this.raycaster.intersectObjects(targets, false)[0];
      const end = hit ? hit.point : origin.clone().addScaledVector(dir, w.range);
      if (hit) {
        const enemy = hit.object.userData.enemy;
        if (enemy && !enemy.dead) {
          const head = hit.object.userData.part === 'head';
          const falloff = hit.distance > w.falloffStart
            ? Math.max(0.3, 1 - (hit.distance - w.falloffStart) / (w.range - w.falloffStart)) : 1;
          const entry = damage.get(enemy) ?? { dmg: 0, head: false };
          entry.dmg += w.damage * (head ? w.headMult : 1) * falloff;
          entry.head ||= head;
          damage.set(enemy, entry);
          this.effects.enemyHit(hit.point, enemy.cfg.color);
        } else {
          const n = hit.face ? hit.face.normal.clone().transformDirection(hit.object.matrixWorld) : new THREE.Vector3(0, 1, 0);
          this.effects.impact(hit.point, n);
        }
      }
      if (i < 4) this.effects.tracer(muzzle, end);
    }

    let anyHit = false, anyKill = false, anyHead = false;
    for (const [enemy, { dmg, head }] of damage) {
      anyHit = true;
      anyHead ||= head;
      if (enemy.takeDamage(dmg, head)) anyKill = true;
    }
    if (anyHit) {
      this.hud.hitmarker(anyKill, anyHead);
      if (anyKill) this.sound.kill();
      else this.sound.hit(anyHead);
    }

    this.bloom = Math.min(w.bloomMax, this.bloom + w.bloom);
    player.addRecoil(w.recoil * (1 - this.aim * 0.4));
    this.syncHud();
  }

  resize(aspect) {
    this.vmCamera.aspect = aspect;
    this.vmCamera.updateProjectionMatrix();
  }
}
