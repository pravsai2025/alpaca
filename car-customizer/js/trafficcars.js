// Low-poly vehicle models for the expressway traffic.
//
// Each vehicle is lofted from cross-sections along its length (x forward, y up,
// z sideways, origin on the ground at the middle of the car), so bodies get a
// sloped bonnet, a raked windscreen, a proper cabin and roof, wheel arches cut
// into the sides and rounded corners in plan — instead of stacked boxes.
// Every part lands in one of a few material "slots" and each slot is merged
// into a single geometry per vehicle type, so a whole type of traffic is still
// drawn with one instanced draw call per material.
import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';

export const SLOTS = ['paint', 'paint2', 'trim', 'tyre', 'glass', 'metal', 'tail', 'head', 'glowTail', 'glowHead', 'pool'];
const S = Object.fromEntries(SLOTS.map((k, i) => [k, i]));

/** Linear interpolation through [[x, y], ...] keys sorted by x. */
function interp(keys, x) {
  if (x <= keys[0][0]) return keys[0][1];
  for (let i = 1; i < keys.length; i++) if (x <= keys[i][0]) { const [x0, y0] = keys[i - 1], [x1, y1] = keys[i]; return y0 + (y1 - y0) * (x - x0) / (x1 - x0); }
  return keys[keys.length - 1][1];
}

/**
 * Loft rings along x. stations: [{ x, ...}] in ascending x; ring(st) returns [[z, y], ...]
 * going counter-clockwise when seen from the front (+z bottom, up the +z side, over the top, down the -z side).
 * Smooth normals along the sides; flat caps on the ends.
 */
function loft(stations, ring, caps = true) {
  const rings = stations.map(st => ring(st).map(([z, y]) => new THREE.Vector3(st.x, y, z)));
  const n = rings[0].length, pos = [], idx = [];
  for (const r of rings) for (const p of r) pos.push(p.x, p.y, p.z);
  for (let i = 0; i < rings.length - 1; i++) for (let j = 0; j < n; j++) {
    const a = i * n + j, a1 = i * n + (j + 1) % n, b = a + n, b1 = a1 + n;
    idx.push(a, b, a1, a1, b, b1);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setIndex(idx); g.computeVertexNormals();
  const out = [g.toNonIndexed()];
  if (caps) for (const [r, back] of [[rings[0], true], [rings[rings.length - 1], false]]) {
    const c = r.reduce((s, p) => s.add(p), new THREE.Vector3()).multiplyScalar(1 / n), cp = [];
    for (let j = 0; j < n; j++) { const p = r[j], q = r[(j + 1) % n]; if (back) cp.push(c.x, c.y, c.z, p.x, p.y, p.z, q.x, q.y, q.z); else cp.push(c.x, c.y, c.z, q.x, q.y, q.z, p.x, p.y, p.z); }
    const cg = new THREE.BufferGeometry(); cg.setAttribute('position', new THREE.Float32BufferAttribute(cp, 3)); cg.computeVertexNormals(); out.push(cg);
  }
  return out;
}

/** Rounded-box cross-section: narrower at the sill, full width through the doors, tucked in at the shoulder. */
const bodyRing = st => {
  const h = st.yt - st.yb, w = st.w, wt = st.wt;
  const pts = [[w * 0.86, st.yb], [w, st.yb + h * 0.2], [w, st.yt - h * 0.3], [(w + wt) / 2, st.yt - h * 0.07], [wt, st.yt]];
  return [...pts, ...pts.slice().reverse().map(([z, y]) => [-z, y])];
};
/** Greenhouse cross-section: belt line to roof, leaning in (tumblehome). */
const cabinRing = st => [[st.w, st.yb], [st.wt, st.yt], [-st.wt, st.yt], [-st.w, st.yb]];

const _up = new THREE.Vector3(0, 1, 0), _x = new THREE.Vector3(1, 0, 0), _m = new THREE.Matrix4();
/** A bar of section t x d running from a to b (pillars, rails, trim lines). */
function strut(a, b, t, d = t) {
  const A = new THREE.Vector3(...a), B = new THREE.Vector3(...b), len = A.distanceTo(B);
  const g = new THREE.BoxGeometry(d, t, len);
  const dir = B.clone().sub(A).normalize();
  _m.lookAt(A, B, Math.abs(dir.y) > 0.95 ? _x : _up); g.applyMatrix4(_m);
  g.translate((A.x + B.x) / 2, (A.y + B.y) / 2, (A.z + B.z) / 2); return g;
}
/** A flat panel lying on the cabin side: pts are [x, y] corners, z follows the glass as it leans in. */
function sidePanel(pts, zAt, s, off = 0.008) {
  const P = pts.map(([x, y]) => [x, y, s * (zAt(y) + off)]), pos = [];
  for (let i = 1; i < P.length - 1; i++) {
    const tri = [P[0], P[i], P[i + 1]];
    // wind each triangle so it faces outwards on this side
    const [a, b, c] = tri, nz = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
    for (const q of (nz * s > 0 ? tri : [a, c, b])) pos.push(...q);
  }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.computeVertexNormals(); return g;
}
function box(w, h, d, x, y, z) { const g = new THREE.BoxGeometry(w, h, d); g.translate(x, y, z); return g; }
/** A soft-edged box (bevelled with a short loft) for lamps, bumpers and trailers. */
function rbox(x0, x1, y0, y1, hw, inset = 0.1) {
  const e = Math.min(inset, (x1 - x0) / 3);
  const st = [x0, x0 + e, x1 - e, x1].map((x, i) => ({ x, yb: y0, yt: y1, w: i === 0 || i === 3 ? hw - e * 0.6 : hw, wt: (i === 0 || i === 3 ? hw - e * 0.6 : hw) - e * 0.5 }));
  return loft(st, bodyRing);
}
/** A flat quad facing +x (dir 1) or -x (dir -1). */
function quadX(x, y, z, w, h, dir) { const g = new THREE.PlaneGeometry(w, h); g.rotateY(dir > 0 ? Math.PI / 2 : -Math.PI / 2); g.translate(x, y, z); return g; }

class Builder {
  constructor() { this.slots = SLOTS.map(() => []); }
  add(slot, ...geos) {
    const keepUv = slot === 'glowTail' || slot === 'glowHead' || slot === 'pool';
    for (const g0 of geos.flat()) {
      const g = g0.index ? g0.toNonIndexed() : g0;
      for (const k of Object.keys(g.attributes)) if (k !== 'position' && k !== 'normal' && !(keepUv && k === 'uv')) g.deleteAttribute(k);
      if (!g.attributes.normal) g.computeVertexNormals();
      this.slots[S[slot]].push(g);
    }
  }
  mirror(slot, fn) { for (const s of [1, -1]) this.add(slot, fn(s)); }
  wheel(x, r, tw, zc, rimR = 0.62) {
    for (const s of [1, -1]) {
      const t = new THREE.CylinderGeometry(r, r * 0.97, tw, 14); t.rotateX(Math.PI / 2); t.translate(x, r, s * zc); this.add('tyre', t);
      const rim = new THREE.CylinderGeometry(r * rimR, r * rimR * 0.92, 0.03, 12); rim.rotateX(Math.PI / 2); rim.translate(x, r, s * (zc + tw / 2 + 0.005)); this.add('metal', rim);
      const hub = new THREE.CylinderGeometry(r * 0.16, r * 0.16, 0.035, 8); hub.rotateX(Math.PI / 2); hub.translate(x, r, s * (zc + tw / 2 + 0.02)); this.add('trim', hub);
    }
  }
  geometries() { return this.slots.map(list => list.length ? mergeGeometries(list) : null); }
}

/**
 * The lower body: one loft from rear bumper to front bumper. The top follows spec.top (boot, belt, bonnet, nose),
 * the bottom follows the sill and rises over each wheel to cut the arches.
 */
function lowerBody(b, o, slot = 'paint') {
  const R = o.r + 0.07, xs = new Set([o.xr, o.xr + 0.05, o.xr + 0.14, o.xr + 0.3, o.xf - 0.3, o.xf - 0.14, o.xf - 0.05, o.xf]);
  for (const [x] of o.top) if (x > o.xr && x < o.xf) xs.add(x);
  for (const wx of o.wheels) { xs.add(wx - R - 0.02); xs.add(wx + R + 0.02); for (let k = 0; k <= 8; k++) xs.add(wx - R * Math.cos(Math.PI * k / 8)); }
  const xsS = [...xs].filter(x => x >= o.xr && x <= o.xf).sort((a, c) => a - c);
  const yb = x => {
    const e = Math.min(x - o.xr, o.xf - x), base = o.bump + (o.sill - o.bump) * Math.min(1, e / 0.45);
    let y = base; for (const wx of o.wheels) { const d = Math.abs(x - wx); if (d <= R) y = Math.max(y, o.r + Math.sqrt(R * R - d * d) * 0.98); }
    return y;
  };
  const wAt = x => { const e = Math.min(x - o.xr, o.xf - x); return o.W / 2 * (e < 0.32 ? 0.9 + 0.1 * Math.sqrt(Math.max(0, e) / 0.32) : 1); };
  const st = xsS.map(x => { const w = wAt(x); return { x, yb: yb(x), yt: interp(o.top, x), w, wt: w * (o.tuck ?? 0.9) }; });
  b.add(slot, loft(st, bodyRing));
  return { yb, yt: x => interp(o.top, x), wAt };
}

/** Glass greenhouse with a painted roof skin, A pillars and (optionally) C pillars. */
function cabin(b, g) {
  const { xa, xb, xc, xd, belt, roof, wB, wR } = g, H = roof - belt;
  const st = [{ x: xd, h: 0 }, { x: xc, h: H }, { x: xb, h: H }, { x: xa, h: 0 }].map(s => ({ x: s.x, yb: belt - 0.04, yt: belt + s.h, w: wB, wt: wB + (wR - wB) * (s.h / H) }));
  if (g.glassTo !== undefined) {
    // vans: glass only for the cab, a painted panel-van body behind it
    const mid = { x: g.glassTo, yb: belt - 0.04, yt: roof, w: wB, wt: wR };
    b.add('glass', loft([mid, st[2], st[3]], cabinRing));
    b.add('paint', loft([st[0], st[1], mid], cabinRing));
  } else b.add('glass', loft(st, cabinRing));
  // roof skin, slightly proud of the glass
  const r0 = xc - 0.04, r1 = xb + 0.04, rs = [r0, r0 + 0.12, r1 - 0.12, r1].map((x, i) => ({ x, yb: roof - 0.045, yt: roof + (i === 0 || i === 3 ? 0.015 : 0.035), w: wR + 0.02, wt: wR - 0.08 }));
  b.add(g.blackRoof ? 'trim' : 'paint', loft(rs, bodyRing));
  // pillars: the A pillar framing the windscreen, painted C pillars and black B pillars lying on the side glass
  const zAt = y => wB + (wR - wB) * Math.max(0, Math.min(1, (y - belt) / H)), ap = g.aPillar ?? 0.075;
  b.mirror('paint', s => strut([xa - ap * 0.5, belt + ap * 0.3, s * (wB + 0.004)], [xb + ap * 0.3, roof - ap * 0.6, s * (wR + 0.006)], ap, 0.045));
  if (g.cPillar) b.mirror('paint', s => sidePanel([[xd, belt], [xd + g.cPillar + 0.12, belt], [xc + g.cPillar, roof - 0.01], [xc, roof - 0.01]], zAt, s));
  if (g.bPillar !== undefined) b.mirror('trim', s => sidePanel([[g.bPillar - 0.05, belt], [g.bPillar + 0.05, belt], [g.bPillar + 0.05 - H * 0.08, roof - 0.01], [g.bPillar - 0.05 - H * 0.08, roof - 0.01]], zAt, s, 0.01));
  // window surround / belt trim
  b.mirror('trim', s => strut([xd + 0.05, belt + 0.012, s * (wB + 0.004)], [xa - 0.05, belt + 0.012, s * (wB + 0.004)], 0.025, 0.02));
  // door mirrors
  if (!g.noMirrors) b.mirror('paint', s => [box(0.16, 0.11, 0.17, xa - 0.12, belt + 0.1, s * (wB + 0.14)), strut([xa - 0.1, belt + 0.06, s * (wB - 0.02)], [xa - 0.1, belt + 0.07, s * (wB + 0.08)], 0.03, 0.06)]);
  if (g.rails) b.mirror('metal', s => strut([xc + 0.05, roof + 0.07, s * (wR - 0.06)], [xb - 0.05, roof + 0.07, s * (wR - 0.06)], 0.035, 0.04));
}

/** Lamps, grille, bumpers, door seams, handles and plates shared by all cars. */
function details(b, o, body) {
  const { xr, xf } = o, ytF = body.yt(xf), ytR = body.yt(xr);
  // headlamps: lens + chrome bezel, and a night glow quad in front of each
  for (const s of [1, -1]) {
    const h = o.head, z = s * h.z;
    b.add('metal', box(0.05, h.h + 0.04, h.w + 0.04, xf - 0.025, h.y, z));
    b.add('head', box(0.05, h.h, h.w, xf - 0.012, h.y, z));
    b.add('glowHead', quadX(xf + 0.06, h.y, z, h.w * 2.6, h.h * 4, 1));
    const t = o.tail, tz = s * t.z;
    b.add('tail', box(0.05, t.h, t.w, xr + 0.012, t.y, tz));
    b.add('glowTail', quadX(xr - 0.06, t.y, tz, t.w * 2.4, t.h * 3.4, -1));
  }
  // grille, lower intake and number plates
  const gr = o.grille;
  b.add('trim', box(0.05, gr.h, gr.w, xf - 0.015, gr.y, 0));
  b.add('trim', box(0.05, 0.1, o.W * 0.55, xf - 0.02, o.bump + 0.1, 0));
  b.add('metal', box(0.03, 0.11, 0.5, xf + 0.005, o.bump + 0.22, 0));
  b.add('metal', box(0.03, 0.11, 0.5, xr - 0.005, (o.plateR ?? o.tail.y - 0.2), 0));
  // bumpers: a dark lower lip front and back
  b.add('trim', rbox(xf - 0.16, xf + 0.012, o.bump - 0.02, o.bump + 0.06, o.W / 2 * 0.88, 0.05));
  b.add('trim', rbox(xr - 0.012, xr + 0.16, o.bump - 0.02, o.bump + 0.06, o.W / 2 * 0.88, 0.05));
  // door shut lines and handles
  for (const x of o.seams || []) {
    const yb = body.yb(x), yt = body.yt(x), h = yt - yb, w = body.wAt(x);
    b.mirror('trim', s => strut([x, yb + h * 0.22, s * (w + 0.002)], [x, yt - h * 0.32, s * (w + 0.002)], 0.012, 0.01));
  }
  for (const x of o.handles || []) { const yt = body.yt(x), yb = body.yb(x), w = body.wAt(x); b.mirror('metal', s => box(0.16, 0.035, 0.03, x, yt - (yt - yb) * 0.35, s * (w + 0.005))); }
  // underbody, so the arches show the tyre with darkness behind it rather than sky
  b.add('trim', box(o.xf - o.xr - 0.9, 0.12, o.W - o.tw * 2 - 0.12, (o.xf + o.xr) / 2, o.r * 0.9, 0));
  // headlight pool on the road at night
  const pool = new THREE.PlaneGeometry(7.5, o.W * 1.7); pool.rotateX(-Math.PI / 2); pool.translate(xf + 4.0, 0.05, 0); b.add('pool', pool);
  return { ytF, ytR };
}

function car(o) {
  const b = new Builder(), body = lowerBody(b, o);
  cabin(b, o.gh);
  if (o.bed) {
    // pickup: dark load bed with painted sides and a tailgate line
    const { x0, x1, y } = o.bed, hw = o.W / 2 - 0.09;
    b.add('trim', box(x1 - x0, 0.02, hw * 2, (x0 + x1) / 2, y + 0.002, 0));
    b.mirror('paint', s => strut([x0, y + 0.04, s * (o.W / 2 - 0.05)], [x1, y + 0.04, s * (o.W / 2 - 0.05)], 0.08, 0.08));
    b.add('paint', box(0.08, 0.08, o.W - 0.1, x0 + 0.02, y + 0.04, 0));
  }
  if (o.spoiler) b.add('paint', box(0.22, 0.04, o.W * 0.7, o.xr + 0.12, body.yt(o.xr + 0.12) + 0.03, 0));
  details(b, o, body);
  for (const wx of o.wheels) b.wheel(wx, o.r, o.tw, o.W / 2 - o.tw / 2 - 0.015, o.rimR);
  return b.geometries();
}

/**
 * Articulated lorry: cab-over tractor with a high box trailer. Between the tractor's drive axles and the
 * trailer's rear bogie there is nothing under the trailer floor (TRUCK.clear above the road), so cars can
 * drive underneath it. TRUCK.solid lists the parts of the length that are solid all the way down.
 */
export const TRUCK = { XF: 6.6, XR: -6.6, clear: 1.75, solid: [[1.9, 6.6], [-6.6, -4.6]] };
function truck() {
  const b = new Builder(), W = 2.5, r = 0.52, tw = 0.36, { XF, XR, clear } = TRUCK, cx = XF - 2.2;
  // tractor cab
  lowerBody(b, { xr: cx, xf: XF, W: 2.45, r, tw, sill: 0.95, bump: 0.42, wheels: [XF - 0.85], top: [[cx, 1.75], [XF, 1.7]], tuck: 0.94 });
  cabin(b, { xa: XF - 0.05, xb: XF - 0.25, xc: cx + 0.05, xd: cx, belt: 1.72, roof: 2.95, wB: 1.2, wR: 1.12, aPillar: 0.1, cPillar: 0.9, noMirrors: true });
  // big mirrors on arms, sun visor, bumper, grille, fuel tanks, exhaust stack, roof fairing
  b.mirror('trim', s => [box(0.12, 0.42, 0.14, XF - 0.15, 2.15, s * 1.48), strut([XF - 0.12, 2.3, s * 1.2], [XF - 0.12, 2.3, s * 1.45], 0.04)]);
  b.add('paint', box(0.35, 0.06, 2.3, XF - 0.08, 3.0, 0));
  b.add('paint', loft([{ x: cx + 0.1, yb: 2.95, yt: clear + 2.5, w: 1.15, wt: 1.0 }, { x: XF - 0.5, yb: 2.95, yt: 3.05, w: 1.15, wt: 1.0 }], bodyRing));
  b.add('trim', rbox(XF - 0.25, XF + 0.08, 0.35, 0.75, 1.22, 0.05));
  b.add('trim', box(0.05, 0.55, 1.4, XF + 0.01, 1.3, 0));
  b.mirror('metal', s => box(0.5, 0.06, 0.28, cx - 0.5, 0.7, s * 1.08));
  b.mirror('metal', s => { const c = new THREE.CylinderGeometry(0.28, 0.28, 1.0, 12); c.rotateZ(Math.PI / 2); c.translate(cx - 1.0, 0.85, s * 0.95); return c; });
  { const c = new THREE.CylinderGeometry(0.07, 0.07, 1.9, 8); c.translate(cx - 0.08, 3.4, 0.9); b.add('metal', c); }
  // tractor chassis rails, fifth wheel, rear mudguards and flaps
  b.mirror('trim', s => box(XF - 2.0, 0.22, 0.18, (XF + 1.95) / 2, 0.78, s * 0.5));
  b.add('metal', box(1.0, 0.1, 1.4, 3.1, 1.0, 0));
  b.mirror('trim', s => [box(2.1, 0.06, 0.5, 3.1, 1.12, s * 0.98), box(0.04, 0.55, 0.5, 2.0, 0.6, s * 0.98)]);
  // trailer: bevelled box on a floor frame high above the road, landing legs just behind the tractor
  b.add('paint2', rbox(XR, cx - 0.25, clear + 0.12, clear + 2.55, W / 2, 0.08));
  b.add('trim', box(cx - 0.25 - XR - 0.1, 0.12, W - 0.02, (XR + cx - 0.25) / 2, clear + 0.06, 0));
  b.mirror('metal', s => strut([XR + 0.1, clear + 0.2, s * (W / 2 + 0.01)], [cx - 0.35, clear + 0.2, s * (W / 2 + 0.01)], 0.06, 0.02));
  b.mirror('trim', s => [box(0.1, clear - 0.5, 0.1, 1.98, clear / 2 + 0.25, s * 0.68), box(0.2, 0.04, 0.2, 1.98, 0.5, s * 0.68)]);
  // rear bogie frame, under-ride bar, mudflaps
  b.mirror('trim', s => box(2.2, 0.25, 0.18, -5.45, clear - 0.12, s * 0.5));
  b.mirror('trim', s => box(0.1, clear - 0.6, 0.1, XR + 0.08, (clear + 0.6) / 2, s * 0.7));
  b.add('trim', box(0.12, 0.18, 2.3, XR - 0.05, 0.62, 0));
  b.mirror('trim', s => box(0.04, 0.55, 0.5, -4.56, 0.6, s * 0.98));
  // rear doors: centre seam, hinge lines and locking bars
  const dy = clear + 1.33;
  b.add('trim', box(0.03, 2.35, 0.03, XR - 0.015, dy, 0));
  b.mirror('trim', s => box(0.03, 2.35, 0.03, XR - 0.015, dy, s * 1.18));
  b.mirror('metal', s => [box(0.05, 2.25, 0.05, XR - 0.03, dy, s * 0.3), box(0.05, 2.25, 0.05, XR - 0.03, dy, s * 0.85)]);
  // lights: headlamps, tail lamps on the bumper, high marker lamps, cab roof lamps, side markers under the trailer
  for (const s of [1, -1]) {
    b.add('metal', box(0.05, 0.24, 0.5, XF, 0.95, s * 0.88)); b.add('head', box(0.05, 0.18, 0.42, XF + 0.015, 0.95, s * 0.88));
    b.add('glowHead', quadX(XF + 0.09, 0.95, s * 0.88, 1.0, 0.7, 1));
    b.add('tail', box(0.05, 0.18, 0.34, XR - 0.11, 0.75, s * 0.9)); b.add('glowTail', quadX(XR - 0.18, 0.75, s * 0.9, 0.85, 0.6, -1));
    b.add('tail', box(0.05, 0.08, 0.2, XR - 0.015, clear + 2.4, s * 1.05)); b.add('glowTail', quadX(XR - 0.06, clear + 2.4, s * 1.05, 0.5, 0.3, -1));
    b.add('head', box(0.1, 0.05, 0.1, XF - 0.15, 3.04, s * 0.7));
    for (const x of [-3.0, -0.5, 1.0]) b.add('tail', box(0.12, 0.05, 0.03, x, clear + 0.1, s * (W / 2 + 0.012)));
  }
  const pool = new THREE.PlaneGeometry(11, 5); pool.rotateX(-Math.PI / 2); pool.translate(XF + 5.8, 0.05, 0); b.add('pool', pool);
  for (const x of [XF - 0.85, 3.6, 2.6]) b.wheel(x, r, tw, 0.98, 0.6);
  for (const x of [-5.0, -5.95]) b.wheel(x, r, tw, 0.98, 0.6);
  return b.geometries();
}

// ---------------------------------------------------------------------------
// Vehicle catalogue. len/wid are the collision footprint used by the AI.
// ---------------------------------------------------------------------------
const MODELS = {
  sedan: () => car({
    xr: -2.3, xf: 2.3, W: 1.82, r: 0.33, tw: 0.22, sill: 0.3, bump: 0.24, wheels: [1.4, -1.38], rimR: 0.64,
    top: [[-2.3, 0.82], [-2.18, 0.92], [-1.95, 0.97], [-1.3, 0.99], [0.9, 0.95], [1.85, 0.86], [2.18, 0.78], [2.3, 0.68]],
    gh: { xa: 0.9, xb: 0.06, xc: -0.82, xd: -1.4, belt: 0.97, roof: 1.44, wB: 0.85, wR: 0.66, cPillar: 0.2, bPillar: -0.33 },
    head: { y: 0.66, z: 0.62, w: 0.34, h: 0.1 }, tail: { y: 0.83, z: 0.58, w: 0.46, h: 0.12 }, grille: { y: 0.52, h: 0.13, w: 0.62 },
    seams: [0.86, -0.32, -1.3], handles: [0.3, -0.62], spoiler: false,
  }),
  hatch: () => car({
    xr: -2.05, xf: 2.05, W: 1.78, r: 0.32, tw: 0.21, sill: 0.3, bump: 0.25, wheels: [1.3, -1.3], rimR: 0.6,
    top: [[-2.05, 0.92], [-1.95, 0.98], [-1.7, 1.0], [0.75, 0.94], [1.6, 0.86], [1.95, 0.77], [2.05, 0.66]],
    gh: { xa: 0.75, xb: -0.05, xc: -1.55, xd: -1.95, belt: 0.99, roof: 1.48, wB: 0.83, wR: 0.68, cPillar: 0.32, bPillar: -0.45 },
    head: { y: 0.68, z: 0.6, w: 0.32, h: 0.11 }, tail: { y: 1.02, z: 0.68, w: 0.18, h: 0.24 }, grille: { y: 0.52, h: 0.12, w: 0.55 },
    seams: [0.72, -0.48], handles: [0.15, -0.95], spoiler: true, plateR: 0.62,
  }),
  suv: () => car({
    xr: -2.375, xf: 2.375, W: 1.95, r: 0.38, tw: 0.26, sill: 0.44, bump: 0.36, wheels: [1.45, -1.45], rimR: 0.62, tuck: 0.93,
    top: [[-2.375, 1.06], [-2.25, 1.14], [-1.9, 1.16], [0.95, 1.13], [1.95, 1.07], [2.27, 1.0], [2.375, 0.9]],
    gh: { xa: 0.95, xb: 0.22, xc: -1.98, xd: -2.28, belt: 1.15, roof: 1.78, wB: 0.92, wR: 0.78, cPillar: 0.34, bPillar: -0.38, rails: true, blackRoof: false },
    head: { y: 0.88, z: 0.66, w: 0.36, h: 0.12 }, tail: { y: 1.05, z: 0.74, w: 0.2, h: 0.26 }, grille: { y: 0.74, h: 0.2, w: 0.8 },
    seams: [0.9, -0.38, -1.15], handles: [0.3, -0.75], plateR: 0.7,
  }),
  van: () => car({
    xr: -2.55, xf: 2.55, W: 2.0, r: 0.36, tw: 0.24, sill: 0.38, bump: 0.3, wheels: [1.75, -1.65], rimR: 0.55, tuck: 0.95,
    top: [[-2.55, 1.14], [-2.45, 1.16], [1.3, 1.14], [1.9, 1.1], [2.35, 1.02], [2.55, 0.88]],
    gh: { xa: 1.35, xb: 0.6, xc: -2.5, xd: -2.52, belt: 1.15, roof: 2.12, wB: 0.98, wR: 0.92, glassTo: 0.0, bPillar: 0.05 },
    head: { y: 0.92, z: 0.7, w: 0.34, h: 0.16 }, tail: { y: 0.82, z: 0.86, w: 0.16, h: 0.4 }, grille: { y: 0.72, h: 0.22, w: 0.9 },
    seams: [1.3, 0.05, -1.4], handles: [0.65, -0.3], plateR: 0.55,
  }),
  pickup: () => car({
    xr: -2.65, xf: 2.65, W: 1.95, r: 0.39, tw: 0.27, sill: 0.48, bump: 0.38, wheels: [1.7, -1.75], rimR: 0.6, tuck: 0.94,
    top: [[-2.65, 1.12], [-2.55, 1.16], [1.0, 1.16], [2.1, 1.1], [2.5, 1.04], [2.65, 0.92]],
    gh: { xa: 1.0, xb: 0.32, xc: -0.62, xd: -0.7, belt: 1.17, roof: 1.86, wB: 0.92, wR: 0.8, cPillar: 0.1, bPillar: 0.0 },
    bed: { x0: -2.6, x1: -0.78, y: 1.16 },
    head: { y: 0.92, z: 0.66, w: 0.36, h: 0.14 }, tail: { y: 0.95, z: 0.86, w: 0.14, h: 0.3 }, grille: { y: 0.78, h: 0.26, w: 0.95 },
    seams: [0.95, -0.02, -0.72], handles: [0.4, -0.45], plateR: 0.62,
  }),
  truck,
};

export const TYPES = [
  { id: 'sedan', n: 12, len: 4.6, wid: 1.82, vMul: 1 },
  { id: 'hatch', n: 9, len: 4.1, wid: 1.78, vMul: 1.02 },
  { id: 'suv', n: 9, len: 4.75, wid: 1.95, vMul: 0.97 },
  { id: 'van', n: 6, len: 5.1, wid: 2.0, vMul: 0.92 },
  { id: 'pickup', n: 5, len: 5.3, wid: 1.95, vMul: 0.95 },
  { id: 'truck', n: 5, len: 13.2, wid: 2.5, vMul: 0.8, solid: TRUCK.solid },
];

// Real-world colour mix: lots of white, silver, grey and black, some blues and reds, the odd bright one.
const CAR_COLORS = [0xf2f2f0, 0xe9e9e6, 0xb9bdc4, 0xa4a8ae, 0x6b7078, 0x3b3f46, 0x15171b, 0x0e0f12, 0x1b3a6b, 0x2459c6, 0x8f1218, 0xc4161c, 0x1f4a35, 0x6e7b5a, 0xcab48a, 0x5a2a1e, 0xe06a1b, 0x2a7f9a];
const VAN_COLORS = [0xf4f4f2, 0xf4f4f2, 0xe8e8e6, 0xb9bdc4, 0x23272e, 0x1d4fa8, 0xc4161c, 0xf2c100];
const CAB_COLORS = [0xc4161c, 0x1d4fa8, 0xf4f4f2, 0x15171b, 0x1f6a3d, 0xe06a1b, 0x6b7078, 0x8f1218];
const TRAILER_COLORS = [0xf4f4f2, 0xe3e4e6, 0xc8ccd2, 0x9aa0a8, 0x1d4fa8, 0xc4161c, 0x2c3138];
export function colorFor(id, k, second = false) {
  const pick = (list, i) => list[((i % list.length) + list.length) % list.length];
  const h = (k * 2654435761) >>> 0;
  if (id === 'truck') return second ? pick(TRAILER_COLORS, (h >>> 5) + k) : pick(CAB_COLORS, h + k * 3);
  if (id === 'van') return pick(VAN_COLORS, h + k);
  return pick(CAR_COLORS, (h >>> 3) + k * 5 + id.length);
}

let soft = null;
/** Soft round glow for lamps and an elongated beam for the road pool, made once on a canvas. */
function glowTextures() {
  if (soft) return soft;
  const mk = (w, h, f) => {
    const c = document.createElement('canvas'); c.width = w; c.height = h; const x = c.getContext('2d'), im = x.createImageData(w, h);
    for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) { const a = Math.max(0, Math.min(1, f(i / (w - 1), j / (h - 1)))); const o = (j * w + i) * 4; im.data[o] = im.data[o + 1] = im.data[o + 2] = 255 * a; im.data[o + 3] = 255; }
    x.putImageData(im, 0, 0); const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; return t;
  };
  const round = mk(64, 64, (u, v) => { const d = Math.hypot(u - 0.5, v - 0.5) * 2; return Math.pow(Math.max(0, 1 - d), 2.2) + 0.6 * Math.pow(Math.max(0, 1 - d * 2.2), 2); });
  // PlaneGeometry u runs along the car (x), v across it; two beams that spread and fade with distance
  const beam = mk(128, 64, (u, v) => {
    const spread = 0.1 + u * 0.22, fade = Math.pow(1 - u, 1.6) * Math.min(1, u / 0.06);
    const lobe = z => Math.exp(-(((v - z) / spread) ** 2));
    return fade * Math.min(1, lobe(0.5 - 0.16 + u * 0.02) + lobe(0.5 + 0.16 - u * 0.02)) * 0.9;
  });
  return (soft = { round, beam });
}

/** Materials for one Traffic instance, in SLOTS order. Lamps burn brighter at night. */
export function makeMaterials(night) {
  const tex = glowTextures();
  const paint = () => new THREE.MeshPhysicalMaterial({ color: 0xffffff, metalness: 0.25, roughness: 0.38, clearcoat: 1, clearcoatRoughness: 0.06, envMapIntensity: 1.1 });
  const glow = (color, map, opacity) => new THREE.MeshBasicMaterial({ color, map, transparent: true, opacity, blending: THREE.AdditiveBlending, depthWrite: false, toneMapped: false });
  return [
    paint(), paint(),
    new THREE.MeshStandardMaterial({ color: 0x141518, roughness: 0.55, metalness: 0.25, envMapIntensity: 0.7 }),
    new THREE.MeshStandardMaterial({ color: 0x0d0d0f, roughness: 0.9, metalness: 0 }),
    new THREE.MeshStandardMaterial({ color: 0x07090d, roughness: 0.12, metalness: 0.35, envMapIntensity: 0.45, flatShading: true }),
    new THREE.MeshStandardMaterial({ color: 0xd4d8de, roughness: 0.3, metalness: 0.6, envMapIntensity: 1.0 }),
    new THREE.MeshStandardMaterial({ color: 0x4a0306, emissive: 0xff1a12, emissiveIntensity: night ? 2.2 : 0.55, roughness: 0.25 }),
    new THREE.MeshStandardMaterial({ color: 0xdfe5ec, emissive: 0xfff2dc, emissiveIntensity: night ? 2.4 : 0.35, roughness: 0.1, metalness: 0.2 }),
    glow(0xff2a1a, tex.round, 0.85),
    glow(0xffe8c4, tex.round, 0.75),
    glow(0xffe2b0, tex.beam, 0.22),
  ];
}

const cache = {};
/** Merged geometry per slot (null where a model has nothing in that slot). */
export function modelGeometry(id) { return cache[id] || (cache[id] = MODELS[id]()); }
