import * as THREE from '../lib/three.module.js';
import { moveAxis } from './physics.js';

export const PLAYER_RADIUS = 0.4;
export const PLAYER_HEIGHT = 1.75;
export const EYE_HEIGHT = 1.6;

const GRAVITY = 22;
const JUMP_SPEED = 8;

export class Player {
  constructor(camera, level, sound) {
    this.camera = camera;
    this.level = level;
    this.sound = sound;
    camera.rotation.order = 'YXZ';
    this.pos = new THREE.Vector3();
    this.vel = new THREE.Vector3();
    this.onDamage = null;
    this.reset();
  }

  reset() {
    this.pos.set(0, 0, 14);
    this.vel.set(0, 0, 0);
    this.yaw = 0;
    this.pitch = 0;
    this.roll = 0;
    this.maxHealth = 100;
    this.health = 100;
    this.alive = true;
    this.onGround = true;
    this.bobT = 0;
    this.bob = 0;
    this.speed = 0;
    this.sprinting = false;
    this.stepped = false;
    this.updateCamera();
  }

  update(dt, input, aiming) {
    const sens = 0.0022 * (aiming ? 0.6 : 1);
    this.yaw -= input.dx * sens;
    this.pitch = THREE.MathUtils.clamp(this.pitch - input.dy * sens, -1.5, 1.5);

    const f = (input.down('KeyW') || input.down('ArrowUp') ? 1 : 0) - (input.down('KeyS') || input.down('ArrowDown') ? 1 : 0);
    const s = (input.down('KeyD') || input.down('ArrowRight') ? 1 : 0) - (input.down('KeyA') || input.down('ArrowLeft') ? 1 : 0);
    const sin = Math.sin(this.yaw), cos = Math.cos(this.yaw);
    let wx = -sin * f + cos * s;
    let wz = -cos * f - sin * s;
    const wl = Math.hypot(wx, wz);
    if (wl > 0) { wx /= wl; wz /= wl; }

    this.sprinting = (input.down('ShiftLeft') || input.down('ShiftRight')) && f > 0 && !aiming;
    const maxSpeed = aiming ? 3.2 : this.sprinting ? 9 : 5.6;
    const k = 1 - Math.exp(-(this.onGround ? 14 : 2.5) * dt);
    this.vel.x += (wx * maxSpeed - this.vel.x) * k;
    this.vel.z += (wz * maxSpeed - this.vel.z) * k;

    if (this.onGround && input.wasPressed('Space')) {
      this.vel.y = JUMP_SPEED;
      this.onGround = false;
      this.sound.jump();
    }
    this.vel.y -= GRAVITY * dt;

    const cs = this.level.colliders;
    if (moveAxis(this.pos, 'x', this.vel.x * dt, PLAYER_RADIUS, PLAYER_HEIGHT, cs)) this.vel.x = 0;
    if (moveAxis(this.pos, 'z', this.vel.z * dt, PLAYER_RADIUS, PLAYER_HEIGHT, cs)) this.vel.z = 0;
    const dy = this.vel.y * dt;
    const wasGround = this.onGround;
    this.onGround = false;
    if (moveAxis(this.pos, 'y', dy, PLAYER_RADIUS, PLAYER_HEIGHT, cs)) {
      if (dy < 0) this.onGround = true;
      this.vel.y = 0;
    }
    if (this.pos.y <= 0) {
      this.pos.y = 0;
      if (this.vel.y < 0) this.vel.y = 0;
      this.onGround = true;
    }
    if (this.onGround && !wasGround) this.sound.land();

    // Head bob + footsteps
    this.speed = Math.hypot(this.vel.x, this.vel.z);
    if (this.onGround && this.speed > 0.5) {
      this.bobT += dt * this.speed * 1.9;
      this.bob = Math.sin(this.bobT) * 0.05 * Math.min(1, this.speed / 5);
      const sv = Math.sin(this.bobT);
      if (sv < -0.95 && !this.stepped) { this.stepped = true; this.sound.step(); }
      if (sv > 0) this.stepped = false;
    } else {
      this.bob *= 0.85;
    }
    this.roll += (-s * 0.015 - this.roll) * Math.min(1, dt * 8);
    this.updateCamera();
  }

  updateCamera() {
    this.camera.position.set(this.pos.x, this.pos.y + EYE_HEIGHT + this.bob, this.pos.z);
    this.camera.rotation.set(this.pitch, this.yaw, this.roll);
  }

  addRecoil(amount) {
    this.pitch = Math.min(1.5, this.pitch + amount);
    this.yaw += (Math.random() - 0.5) * amount * 0.6;
  }

  takeDamage(amount, sourcePos) {
    if (!this.alive) return;
    this.health -= amount;
    this.sound.hurt();
    if (this.health <= 0) {
      this.health = 0;
      this.alive = false;
    }
    this.onDamage?.(amount, sourcePos);
  }

  heal(amount) {
    this.health = Math.min(this.maxHealth, this.health + amount);
  }
}
