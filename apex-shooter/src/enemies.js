import * as THREE from '../lib/three.module.js';
import { moveAxis } from './physics.js';
import { PLAYER_RADIUS, PLAYER_HEIGHT, EYE_HEIGHT } from './player.js';
import { glowTexture } from './effects.js';

export const ENEMY_TYPES = {
  // Fast melee rusher
  runner: { hp: 55, speed: 6.4, color: 0xff5533, eye: 0xffee00, scale: 0.9, melee: 12, meleeRate: 0.8, score: 100 },
  // Keeps its distance and fires plasma bolts
  gunner: { hp: 90, speed: 3.4, color: 0x2f8fff, eye: 0xff2a2a, scale: 1.0, fireRate: 1.7, projSpeed: 19, projDamage: 9, keepDist: 13, score: 150 },
  // Slow, huge, hits hard
  brute: { hp: 420, speed: 2.6, color: 0x9a3dff, eye: 0x00ffd5, scale: 1.55, melee: 28, meleeRate: 1.3, score: 500 },
};

const GRAVITY = 22;
const MAX_ALIVE = 14;

const GEO = {
  body: new THREE.BoxGeometry(0.8, 0.9, 0.5),
  head: new THREE.BoxGeometry(0.5, 0.42, 0.45),
  visor: new THREE.BoxGeometry(0.42, 0.09, 0.04),
  leg: new THREE.BoxGeometry(0.26, 0.78, 0.3).translate(0, -0.39, 0),
  arm: new THREE.BoxGeometry(0.2, 0.7, 0.22).translate(0, -0.3, 0),
  gun: new THREE.BoxGeometry(0.13, 0.55, 0.13).translate(0, -0.6, 0),
  projectile: new THREE.SphereGeometry(0.12, 10, 8),
};
const DARK = new THREE.MeshStandardMaterial({ color: 0x1b1e26, roughness: 0.5, metalness: 0.7 });
const EYE_MATS = {};
const eyeMat = (c) => (EYE_MATS[c] ??= new THREE.MeshStandardMaterial({ color: c, emissive: c, emissiveIntensity: 3 }));

const tmpV = new THREE.Vector3();
const tmpV2 = new THREE.Vector3();

function lerpAngle(a, b, t) {
  let d = ((b - a + Math.PI) % (Math.PI * 2)) - Math.PI;
  if (d < -Math.PI) d += Math.PI * 2;
  return a + d * t;
}

class Enemy {
  constructor(type, hpScale, pos, mgr) {
    const cfg = ENEMY_TYPES[type];
    this.type = type;
    this.cfg = cfg;
    this.mgr = mgr;
    this.maxHp = this.hp = cfg.hp * hpScale;
    this.pos = pos.clone();
    this.vel = new THREE.Vector3();
    this.r = 0.42 * cfg.scale;
    this.h = 2.1 * cfg.scale;
    this.dead = false;
    this.deathT = 0;
    this.onGround = true;
    this.fireCool = 1 + Math.random() * 1.5;
    this.meleeCool = 0.3;
    this.walk = Math.random() * 6;
    this.flash = 0;
    this.swing = 0;
    this.strafeDir = Math.random() < 0.5 ? -1 : 1;
    this.strafeT = 1 + Math.random() * 2;
    this.stuckT = 0;
    this.detour = new THREE.Vector3();
    this.detourT = 0;
    this.hasLOS = true;
    this.hitMeshes = [];

    const g = (this.group = new THREE.Group());
    g.rotation.order = 'YXZ';
    this.mat = new THREE.MeshStandardMaterial({ color: cfg.color, roughness: 0.45, metalness: 0.5 });
    const eye = eyeMat(cfg.eye);
    const mk = (geo, mat, x, y, z, parent = g, part = null) => {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(x, y, z);
      m.castShadow = true;
      parent.add(m);
      if (part) {
        m.userData = { enemy: this, part };
        this.hitMeshes.push(m);
      }
      return m;
    };
    mk(GEO.body, this.mat, 0, 1.25, 0, g, 'body');
    mk(GEO.head, DARK, 0, 1.92, 0, g, 'head');
    mk(GEO.visor, eye, 0, 1.95, 0.23, g, 'head');
    this.legL = mk(GEO.leg, DARK, -0.2, 0.8, 0, g, 'body');
    this.legR = mk(GEO.leg, DARK, 0.2, 0.8, 0, g, 'body');
    this.armL = mk(GEO.arm, this.mat, -0.52, 1.62, 0, g, 'body');
    this.armR = mk(GEO.arm, this.mat, 0.52, 1.62, 0, g, 'body');
    if (type === 'gunner') {
      mk(GEO.gun, DARK, 0, 0, 0.02, this.armR);
      this.armR.rotation.x = -Math.PI / 2;
    }
    if (type === 'brute') {
      // shoulder plates
      mk(new THREE.BoxGeometry(0.4, 0.2, 0.5), DARK, -0.55, 1.75, 0);
      mk(new THREE.BoxGeometry(0.4, 0.2, 0.5), DARK, 0.55, 1.75, 0);
    }
    g.scale.setScalar(cfg.scale);
    g.position.copy(this.pos);
  }

  get center() { return tmpV2.set(this.pos.x, this.pos.y + this.h * 0.6, this.pos.z); }

  takeDamage(amount, head) {
    if (this.dead) return false;
    this.hp -= amount;
    this.flash = 1;
    if (this.hp <= 0) {
      this.dead = true;
      this.mgr.handleKill(this, head);
      return true;
    }
    return false;
  }

  /** Returns false when the enemy should be removed from the scene. */
  update(dt, player) {
    const g = this.group;
    if (this.flash > 0) {
      this.flash = Math.max(0, this.flash - dt * 6);
      this.mat.emissive.setRGB(this.flash, this.flash, this.flash);
    }

    if (this.dead) {
      this.deathT += dt;
      g.rotation.x = -Math.min(1, this.deathT / 0.45) * Math.PI / 2;
      if (this.deathT > 1) g.position.y = this.pos.y - (this.deathT - 1) * 0.8;
      return this.deathT < 2.2;
    }

    const cfg = this.cfg;
    const toP = tmpV.set(player.pos.x - this.pos.x, 0, player.pos.z - this.pos.z);
    const dist = toP.length();
    if (dist > 0.001) toP.divideScalar(dist);
    g.rotation.y = lerpAngle(g.rotation.y, Math.atan2(toP.x, toP.z), 1 - Math.exp(-10 * dt));

    // --- Decide movement direction ---
    const move = new THREE.Vector3();
    if (this.type === 'gunner') {
      this.strafeT -= dt;
      if (this.strafeT <= 0) { this.strafeDir *= -1; this.strafeT = 1.5 + Math.random() * 2; }
      if (!this.hasLOS || dist > cfg.keepDist + 3) move.copy(toP);
      else if (dist < cfg.keepDist - 5) move.copy(toP).multiplyScalar(-0.8);
      else move.set(-toP.z, 0, toP.x).multiplyScalar(this.strafeDir * 0.7);
    } else if (dist > this.r + PLAYER_RADIUS + 0.35) {
      move.copy(toP);
    }
    if (this.detourT > 0) {
      this.detourT -= dt;
      move.copy(this.detour);
    }
    for (const o of this.mgr.enemies) {
      if (o === this || o.dead) continue;
      const dx = this.pos.x - o.pos.x, dz = this.pos.z - o.pos.z;
      const l = Math.hypot(dx, dz), min = this.r + o.r + 0.4;
      if (l < min && l > 0.001) {
        move.x += (dx / l) * (min - l) * 1.5;
        move.z += (dz / l) * (min - l) * 1.5;
      }
    }
    if (move.lengthSq() > 1) move.normalize();

    // --- Move with collision ---
    const cs = this.mgr.level.colliders;
    const speed = cfg.speed;
    const ix = move.x * speed * dt, iz = move.z * speed * dt;
    const sx = this.pos.x, sz = this.pos.z;
    const hx = moveAxis(this.pos, 'x', ix, this.r, this.h, cs);
    const hz = moveAxis(this.pos, 'z', iz, this.r, this.h, cs);
    this.vel.y -= GRAVITY * dt;
    const dy = this.vel.y * dt;
    this.onGround = false;
    if (moveAxis(this.pos, 'y', dy, this.r, this.h, cs)) {
      if (dy < 0) this.onGround = true;
      this.vel.y = 0;
    }
    if (this.pos.y <= 0) { this.pos.y = 0; this.vel.y = 0; this.onGround = true; }

    const blocker = hx || hz;
    const intended = Math.hypot(ix, iz);
    const moved = Math.hypot(this.pos.x - sx, this.pos.z - sz);
    if (blocker && this.onGround && blocker.max.y - this.pos.y < 1.6) {
      this.vel.y = 8.2; // hop over low cover
    } else if (intended > 0.001 && moved < intended * 0.3) {
      this.stuckT += dt;
      if (this.stuckT > 0.35 && this.detourT <= 0) {
        const side = Math.random() < 0.5 ? -1 : 1;
        this.detour.set(-toP.z * side, 0, toP.x * side);
        this.detourT = 0.8 + Math.random() * 0.8;
        this.stuckT = 0;
      }
    } else {
      this.stuckT = 0;
    }
    g.position.copy(this.pos);

    // --- Animation ---
    const moving = Math.min(1, moved / dt / 3);
    this.walk += moved * 3.2;
    const sw = Math.sin(this.walk) * 0.7 * moving;
    this.legL.rotation.x = sw;
    this.legR.rotation.x = -sw;
    this.armL.rotation.x = -sw * 0.8;
    if (this.type !== 'gunner') {
      this.swing = Math.max(0, this.swing - dt * 4);
      this.armR.rotation.x = sw * 0.8 - Math.sin(this.swing * Math.PI) * 2.2;
    }

    // --- Attacks ---
    const vertical = Math.abs(player.pos.y - this.pos.y);
    if (cfg.melee) {
      this.meleeCool -= dt;
      if (dist < this.r + PLAYER_RADIUS + 0.7 && vertical < 1.8 && this.meleeCool <= 0) {
        this.meleeCool = cfg.meleeRate;
        this.swing = 1;
        player.takeDamage(cfg.melee, this.pos);
      }
    }
    if (this.type === 'gunner') {
      this.fireCool -= dt;
      if (this.fireCool <= 0) {
        const eye = new THREE.Vector3(this.pos.x, this.pos.y + 1.9, this.pos.z);
        const target = new THREE.Vector3(player.pos.x, player.pos.y + EYE_HEIGHT - 0.3, player.pos.z);
        this.hasLOS = dist < 50 && this.mgr.lineOfSight(eye, target);
        if (this.hasLOS) {
          g.updateMatrixWorld();
          const muzzle = this.armR.localToWorld(new THREE.Vector3(0, -0.9, 0));
          // lead the target a little, plus some inaccuracy
          target.addScaledVector(player.vel, (dist / cfg.projSpeed) * 0.5);
          target.x += (Math.random() - 0.5) * 1.2;
          target.y += (Math.random() - 0.5) * 0.8;
          target.z += (Math.random() - 0.5) * 1.2;
          const dir = target.sub(muzzle).normalize();
          this.mgr.spawnProjectile(muzzle, dir.multiplyScalar(cfg.projSpeed), cfg.projDamage);
          this.mgr.sound.enemyShot(dist);
          this.fireCool = cfg.fireRate * (0.8 + Math.random() * 0.4);
        } else {
          this.fireCool = 0.4;
        }
      }
    }
    return true;
  }
}

export class EnemyManager {
  constructor({ scene, level, player, effects, sound }) {
    Object.assign(this, { scene, level, player, effects, sound });
    this.enemies = [];
    this.hitMeshes = [];
    this.projectiles = [];
    this.pickups = [];
    this.queue = [];
    this.raycaster = new THREE.Raycaster();
    this.onKill = null;
    this.projMat = new THREE.MeshBasicMaterial({ color: 0xff3355 });
    this.projGlow = new THREE.SpriteMaterial({
      map: glowTexture(), color: 0xff2244, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true,
    });
    this.healthGlow = new THREE.SpriteMaterial({
      map: glowTexture(), color: 0x33ff88, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0.6,
    });
  }

  clear() {
    for (const e of this.enemies) this.scene.remove(e.group);
    for (const p of this.projectiles) this.scene.remove(p.mesh);
    for (const p of this.pickups) this.scene.remove(p.mesh);
    this.enemies = [];
    this.hitMeshes = [];
    this.projectiles = [];
    this.pickups = [];
    this.queue = [];
  }

  startWave(n) {
    const count = 4 + n * 2;
    const brutes = Math.floor(n / 3);
    const gunners = Math.round((count - brutes) * Math.min(0.5, 0.15 + 0.07 * n));
    const list = [];
    for (let i = 0; i < brutes; i++) list.push('brute');
    for (let i = 0; i < gunners; i++) list.push('gunner');
    while (list.length < count) list.push('runner');
    // shuffle, but keep brutes toward the end of the wave
    list.sort(() => Math.random() - 0.5);
    list.sort((a, b) => (a === 'brute') - (b === 'brute'));
    this.queue = list;
    this.hpScale = 1 + (n - 1) * 0.08;
    this.spawnInterval = Math.max(0.45, 1.6 - n * 0.1);
    this.spawnTimer = 0.5;
  }

  get alive() { return this.enemies.filter((e) => !e.dead).length; }
  get remaining() { return this.queue.length + this.alive; }
  waveDone() { return this.remaining === 0; }

  spawnOne(type) {
    const p = this.player.pos;
    const options = [...this.level.spawnPoints]
      .sort((a, b) => b.distanceToSquared(p) - a.distanceToSquared(p))
      .slice(0, 4);
    const base = options[Math.floor(Math.random() * options.length)];
    const pos = base.clone().add(new THREE.Vector3((Math.random() - 0.5) * 4, 0, (Math.random() - 0.5) * 4));
    const e = new Enemy(type, this.hpScale, pos, this);
    this.enemies.push(e);
    this.hitMeshes.push(...e.hitMeshes);
    this.scene.add(e.group);
    this.effects.ring(pos, e.cfg.color);
    this.sound.spawn();
  }

  handleKill(enemy, head) {
    const set = new Set(enemy.hitMeshes);
    this.hitMeshes = this.hitMeshes.filter((m) => !set.has(m));
    this.effects.burst(enemy.center.clone(), enemy.cfg.color);
    this.sound.enemyDeath();
    const dropChance = enemy.type === 'brute' ? 1 : 0.22;
    if (Math.random() < dropChance) this.spawnPickup(enemy.pos);
    this.onKill?.(enemy, head);
  }

  spawnPickup(pos) {
    const g = new THREE.Group();
    const white = new THREE.MeshStandardMaterial({ color: 0xeeeeee, roughness: 0.4 });
    const green = new THREE.MeshStandardMaterial({ color: 0x22ff77, emissive: 0x22ff77, emissiveIntensity: 1.5 });
    g.add(new THREE.Mesh(new THREE.BoxGeometry(0.5, 0.35, 0.5), white));
    const a = new THREE.Mesh(new THREE.BoxGeometry(0.36, 0.37, 0.12), green);
    const b = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.37, 0.36), green);
    g.add(a, b);
    const glow = new THREE.Sprite(this.healthGlow);
    glow.scale.setScalar(1.4);
    g.add(glow);
    g.position.set(pos.x, pos.y + 0.5, pos.z);
    this.scene.add(g);
    this.pickups.push({ mesh: g, life: 20, baseY: pos.y + 0.5, t: Math.random() * 6 });
  }

  spawnProjectile(origin, vel, damage) {
    const m = new THREE.Mesh(GEO.projectile, this.projMat);
    const glow = new THREE.Sprite(this.projGlow);
    glow.scale.setScalar(0.9);
    m.add(glow);
    m.position.copy(origin);
    this.scene.add(m);
    this.projectiles.push({ mesh: m, vel, damage, life: 4, origin: origin.clone() });
  }

  lineOfSight(from, to) {
    const dir = tmpV2.subVectors(to, from);
    const dist = dir.length();
    this.raycaster.set(from, dir.divideScalar(dist));
    this.raycaster.far = dist;
    return this.raycaster.intersectObjects(this.level.solids, false).length === 0;
  }

  update(dt) {
    const player = this.player;

    if (this.queue.length) {
      this.spawnTimer -= dt;
      if (this.spawnTimer <= 0 && this.alive < MAX_ALIVE) {
        this.spawnOne(this.queue.shift());
        this.spawnTimer = this.spawnInterval;
      }
    }

    for (let i = this.enemies.length - 1; i >= 0; i--) {
      const e = this.enemies[i];
      if (!e.update(dt, player)) {
        this.scene.remove(e.group);
        e.mat.dispose();
        this.enemies.splice(i, 1);
      }
    }

    // Projectiles (sub-stepped so they can't tunnel through cover)
    const cs = this.level.colliders;
    outer: for (let i = this.projectiles.length - 1; i >= 0; i--) {
      const pr = this.projectiles[i];
      pr.life -= dt;
      const p = pr.mesh.position;
      for (let s = 0; s < 3; s++) {
        p.addScaledVector(pr.vel, dt / 3);
        const dx = p.x - player.pos.x, dz = p.z - player.pos.z;
        if (player.alive && dx * dx + dz * dz < 0.5 * 0.5 && p.y > player.pos.y && p.y < player.pos.y + PLAYER_HEIGHT) {
          player.takeDamage(pr.damage, pr.origin);
          this.removeProjectile(i);
          continue outer;
        }
        if (p.y < 0 || pr.life <= 0 || cs.some((b) => b.containsPoint(p))) {
          this.effects.spawn(p.clone(), 10, 0xff3355, 3, 0.3);
          this.removeProjectile(i);
          continue outer;
        }
      }
    }

    // Health pickups
    for (let i = this.pickups.length - 1; i >= 0; i--) {
      const pk = this.pickups[i];
      pk.life -= dt;
      pk.t += dt;
      pk.mesh.rotation.y += dt * 2;
      pk.mesh.position.y = pk.baseY + Math.sin(pk.t * 3) * 0.12;
      pk.mesh.visible = pk.life > 5 || Math.sin(pk.t * 20) > 0;
      const d = Math.hypot(pk.mesh.position.x - player.pos.x, pk.mesh.position.z - player.pos.z);
      const vy = Math.abs(pk.baseY - 0.5 - player.pos.y);
      if (player.alive && d < 1.2 && vy < 1.5 && player.health < player.maxHealth) {
        player.heal(35);
        this.sound.pickup();
        this.scene.remove(pk.mesh);
        this.pickups.splice(i, 1);
        this.onPickup?.();
      } else if (pk.life <= 0) {
        this.scene.remove(pk.mesh);
        this.pickups.splice(i, 1);
      }
    }
  }

  removeProjectile(i) {
    this.scene.remove(this.projectiles[i].mesh);
    this.projectiles.splice(i, 1);
  }
}
