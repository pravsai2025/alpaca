// Exports the car catalogue from the web version into godot/data/catalog.json, so both
// versions of Apex Garage share one source of truth. Run from the repo root:
//   node godot/tools/export_catalog.mjs
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as D from '../../car-customizer/js/data.js';
import { computeStats, resolve } from '../../car-customizer/js/stats.js';

const TAU = Math.PI * 2, TYRE_C = 1.4;
const TYRE_B = { street: 13, sport: 15, semi: 19, drag: 11, stretch: 12 };
const ROLL_FRONT = { stock: 0.57, springs: 0.55, coil: 0.52, air: 0.54 };

/** The physics constants the web version builds in Drive.enter() + _applySetup(), for the stock build. */
function physics(build) {
  const stats = computeStats(build), r = resolve(build), c = r.car;
  const L = c.dims.wb, front = c.layout === 'front' ? 0.53 : c.layout === 'mid' ? 0.43 : 0.39;
  const m = stats.weight + 80, vTop = stats.top / 3.6 * 1.06, B = TYRE_B[r.tire.id] || 15;
  const mu = 1.1 * r.tire.grip * (1 + r.susp.handling * 0.004), pe = D.pressureEffect(32);
  const fi0 = r.turbo.gain + r.sc.gain * (r.turbo.gain ? 0.6 : 1), cap = Math.max(fi0, D.ENGINE_LIMIT - 1);
  const boostK = fi0 > 0 ? Math.min(fi0, cap) / fi0 : 1;
  const tg0 = r.turbo.gain, sg0 = r.sc.gain * (r.turbo.gain ? 0.6 : 1), lag0 = r.turbo.lag || 0.3;
  return {
    m, L, a: L * (1 - front), R: c.tireR, h: 0.5, gc: c.gc, Iz: m * L * L * 0.26, len: c.dims.L, wid: c.dims.W,
    powerW: stats.hp * 745.7, redline: stats.redline, idle: r.engine.idle, launch: Math.min(stats.redline * 0.55, 4800), rev: r.engine.rev,
    final: stats.redline * TAU * c.tireR / (60 * D.GEAR_DEFAULT[5] * vTop), gears: D.GEAR_DEFAULT,
    mu, muR: mu * 1.04 * Math.sqrt(c.tireW[1] / c.tireW[0]) * (r.tire.id === 'drag' ? 0.9 : 1), launchGrip: r.tire.launch || 1,
    B, aPeak: Math.tan(Math.PI / (2 * TYRE_C)) / B, rollF: ROLL_FRONT[r.susp.id] || 0.56,
    split: c.drive === 'AWD' ? 0.38 : c.drive === 'FWD' ? 1 : 0,
    cda: c.cda * (1 + ((r.kit.drag || 0) + (r.spoiler.drag || 0)) * 2.2), down: stats.down,
    tg: tg0 * boostK, sg: sg0 * boostK, lag: lag0 * (0.75 + 0.25 * boostK), spoolAt: r.turbo.spoolAt || 0.3, track: c.dims.W * 0.84,
    pf: pe, pr: pe,
  };
}

const cars = D.CARS.map(car => {
  const build = D.defaultBuild(car), st = computeStats(build), e = D.byId(D.ENGINES, build.engine);
  return {
    id: car.id, brand: car.brand, name: car.name, price: car.price, drive: car.drive, layout: car.layout, color: car.color,
    dims: car.dims, gc: car.gc, tireR: car.tireR, tireW: car.tireW, rim: car.rim,
    profile: { ...D.PROFILE_DEFAULTS, ...car.profile },
    engine: { id: e.id, name: e.name, kind: e.kind, cyl: e.cyl, tone: e.tone, noise: e.noise, redline: e.redline, idle: e.idle },
    stats: { hp: Math.round(st.hp), tq: Math.round(st.tq), weight: Math.round(st.weight), t100: +st.t100.toFixed(2), top: Math.round(st.top), handling: Math.round(st.handling) },
    phys: physics(build),
  };
});

const out = join(dirname(fileURLToPath(import.meta.url)), '..', 'data', 'catalog.json');
writeFileSync(out, JSON.stringify({ version: 1, paintColors: D.PAINT_COLORS, cars }, null, 1));
console.log(`Wrote ${cars.length} cars to ${out}`);
