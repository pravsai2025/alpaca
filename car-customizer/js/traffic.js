// AI traffic for the expressway.
//
// Every vehicle follows its lane using the Intelligent Driver Model (it keeps a
// speed-dependent gap to whatever is in front, including the player), changes
// lane to get round slower traffic when the neighbouring lane is clear, and is
// recycled ahead of / behind the player so the road is always populated without
// simulating the whole loop.
import * as THREE from 'three';
import { TYPES, SLOTS, modelGeometry, makeMaterials, colorFor } from './trafficcars.js';

const AHEAD = 620, BEHIND = 230;

export class Traffic {
  /** opts.sync: positions are a pure function of the shared server clock, so every player in a room sees identical traffic. */
  constructor(road, opts = {}) {
    this.sync = !!opts.sync; const mul = this.sync ? 4 : 1;
    this.road = road; this.group = new THREE.Group(); this.cars = []; this.meshes = [];
    // vehicle models live in trafficcars.js: one instanced mesh per vehicle type and material
    this.night = opts.night !== false;
    const mats = makeMaterials(this.night), glows = new Set(['glowTail', 'glowHead', 'pool']);
    for (const t of TYPES) {
      const set = [];
      modelGeometry(t.id).forEach((geo, i) => {
        if (!geo) return;
        const slot = SLOTS[i], m = new THREE.InstancedMesh(geo, mats[i], t.n * mul);
        m.frustumCulled = false; m.name = 'traffic-' + t.id + '-' + slot;
        m.castShadow = slot === 'paint' || slot === 'paint2' || slot === 'glass' || slot === 'tyre';   // the body silhouette is enough for the shadow map
        if (glows.has(slot)) { m.visible = this.night; m.renderOrder = 2; }
        if (slot === 'paint' || slot === 'paint2') { for (let k = 0; k < t.n * mul; k++) m.setColorAt(k, new THREE.Color(colorFor(t.id, k, slot === 'paint2'))); m.instanceColor.needsUpdate = true; }
        this.group.add(m); set.push(m);
      });
      for (let k = 0; k < t.n * mul; k++) this.cars.push({ type: t, set, k, s: 0, lat: 0, lane: 0, v: 25, vDes: 25, cool: Math.random() * 6, pds: 0, hitT: 0 });
    }
    this.dummy = new THREE.Object3D();
  }

  /** Synced traffic: lay every vehicle out around the whole loop from the room's seed. Each lane moves at one speed. */
  seed(seed) {
    let x = seed >>> 0; const rnd = () => { x = (x * 1664525 + 1013904223) >>> 0; return x / 4294967296; };
    const { lanes, len } = this.road, per = lanes.map(() => []);
    this.cars.forEach((c, i) => per[i % lanes.length].push(c));
    per.forEach((list, lane) => {
      const gap = len / list.length;
      list.forEach((c, k) => { c.lane = lane; c.lat = lanes[lane]; c.s0 = k * gap + (rnd() - 0.5) * gap * 0.5; c.v = c.vDes = 21 + lane * 3; c.pds = 0; c.hitT = 0; });
    });
  }

  _wrap(d) { const L = this.road.len; return ((d + L / 2) % L + L) % L - L / 2; }

  _place(c, s, lane) {
    const { lanes } = this.road;
    c.s = s; c.lane = lane ?? Math.floor(Math.random() * lanes.length); c.lat = lanes[c.lane];
    // faster traffic keeps to the higher-numbered lanes
    c.vDes = (22 + c.lane * 2.6 + Math.random() * 5) * c.type.vMul; c.v = c.vDes * (0.85 + Math.random() * 0.15); c.cool = 2 + Math.random() * 6;
  }

  /** Spread the traffic around the player's position. */
  reset(sP) {
    const taken = [];
    for (const c of this.cars) {
      let s, lane, ok, tries = 0;
      do {
        s = sP - BEHIND + Math.random() * (AHEAD + BEHIND); lane = Math.floor(Math.random() * this.road.lanes.length);
        ok = Math.abs(s - sP) > 45 && !taken.some(t => t[1] === lane && Math.abs(t[0] - s) < 34);
      } while (!ok && ++tries < 40);
      taken.push([s, lane]); this._place(c, s, lane); c.pds = this._wrap(c.s - sP);
    }
  }

  _free(c, lane, back, front, pl) {
    const lat = this.road.lanes[lane];
    for (const o of this.cars) { if (o === c || Math.abs(o.lat - lat) > 2.2 && o.lane !== lane) continue; const d = this._wrap(o.s - c.s); if (d > -back && d < front) return false; }
    if (pl) { const d = this._wrap(pl.s - c.s), closing = Math.max(0, pl.v - c.v); if (Math.abs(pl.lat - lat) < 2.6 && d > -(back + closing * 2.8) && d < front) return false; }
    return true;
  }

  /**
   * pl = { s, lat, v, len, wid } in road coordinates.
   * Returns { passes: [{gap, side}], hit: {car, dLat, dLong} | null }.
   */
  update(dt, pl, clock = 0) {
    const { lanes, at, len } = this.road, cars = this.cars, out = { passes: [], hit: null };
    for (const c of cars) {
      let ds, target = lanes[c.lane];
      if (this.sync) { c.s = (c.s0 + c.v * clock) % len; ds = this._wrap(c.s - pl.s); if (Math.abs(c.pds - ds) > 60) c.pds = ds; }
      else {
      // --- car following (IDM): nearest vehicle ahead in this lane, the player included
      let gap = 1e9, dv = 0, lv = 0;
      const consider = (s, lat, v, len) => { if (Math.abs(lat - c.lat) > 2.1) return; const d = this._wrap(s - c.s) - (len + c.type.len) / 2; if (d > -1 && d < gap) { gap = Math.max(0.5, d); dv = c.v - v; lv = v; } };
      for (const o of cars) if (o !== c) consider(o.s, o.lat, o.v, o.type.len);
      consider(pl.s, pl.lat, pl.v, pl.len);
      const want = 3 + c.v * 1.15 + c.v * dv / (2 * Math.sqrt(1.5 * 2.6));
      let acc = 1.5 * (1 - Math.pow(c.v / c.vDes, 4) - (gap < 200 ? (want / gap) ** 2 : 0));
      c.v = Math.max(0, c.v + Math.max(-7, acc) * dt);
      if (gap < 1.5) c.v = Math.min(c.v, Math.max(0, lv));         // never drive into the vehicle ahead
      c.v = Math.min(c.v, c.vDes * 1.25);
      c.s += c.v * dt;
      // --- lane changes: get round slower traffic, drift back out of the fast lanes when clear
      c.cool -= dt;
      if (Math.abs(c.lat - target) > 0.02) c.lat += Math.sign(target - c.lat) * Math.min(Math.abs(target - c.lat), 1.25 * dt);
      else if (c.cool <= 0) {
        let to = -1;
        if (gap < 30 && dv > -0.5) { for (const l of [c.lane + 1, c.lane - 1]) if (l >= 0 && l < lanes.length && this._free(c, l, 16 + c.type.len, 30 + c.type.len, pl)) { to = l; break; } }
        else if (Math.random() < 0.04 * dt * 60 / 60) { const l = c.lane + (Math.random() < 0.5 ? 1 : -1); if (l >= 0 && l < lanes.length && this._free(c, l, 22, 36, pl)) to = l; }
        if (to >= 0) { c.lane = to; c.cool = 5 + Math.random() * 7; } else c.cool = 0.6;
      }
      // --- keep the traffic around the player
      ds = this._wrap(c.s - pl.s);
      if (ds < -BEHIND || ds > AHEAD + 60) {
        // re-enter out of sight, in a gap; if there is none this frame, try again on the next one
        const ahead = ds < 0, s0 = c.s, l0 = c.lane; let ok = false;
        for (let k = 0; k < 6 && !ok; k++) { this._place(c, ahead ? pl.s + AHEAD - Math.random() * 140 : pl.s - BEHIND + Math.random() * 50); ok = this._free(c, c.lane, 34 + c.type.len, 34 + c.type.len); }
        if (!ok) { c.s = s0; c.lane = l0; c.lat = lanes[l0]; }
        ds = this._wrap(c.s - pl.s); c.pds = ds;
      }
      }
      // --- interaction with the player
      const dLat = pl.lat - c.lat, halfW = (pl.wid + c.type.wid) / 2;
      c.hitT = Math.max(0, c.hitT - dt);
      // vehicles with an open underside (the lorry trailer) are only solid along parts of their length
      let hit = null;
      if (Math.abs(dLat) < halfW - 0.05) for (const [x0, x1] of c.type.solid || [[-c.type.len / 2, c.type.len / 2]]) {
        const sds = ds + (x0 + x1) / 2, halfL = (pl.len + x1 - x0) / 2;
        if (Math.abs(sds) < halfL && (!hit || Math.abs(sds) < Math.abs(hit.ds))) hit = { car: c, ds: sds, dLat, halfL, halfW, fresh: c.hitT <= 0 };
      }
      if (hit) { if (!out.hit || Math.abs(hit.ds) < Math.abs(out.hit.ds)) out.hit = hit; c.hitT = 1.5; }
      else if (c.pds > 0 && ds <= 0 && c.pds - ds < 25 && pl.v - c.v > 3 && c.hitT <= 0) out.passes.push({ gap: Math.abs(dLat) - halfW, side: Math.sign(dLat) || 1 });
      c.pds = ds;
      // --- draw
      const p = at(c.s), d = this.dummy, sl = (at(c.s + 3).y - at(c.s - 3).y) / 6;
      d.position.set(p.x + p.nx * c.lat, p.y, p.z + p.nz * c.lat); d.rotation.set(0, Math.atan2(-p.tz, p.tx) + (target - c.lat) * 0.035, Math.atan(sl)); d.updateMatrix();
      for (const m of c.set) m.setMatrixAt(c.k, d.matrix);
    }
    for (const c of cars) if (c.k === 0) for (const m of c.set) m.instanceMatrix.needsUpdate = true;
    return out;
  }
}
