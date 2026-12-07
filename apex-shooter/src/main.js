import * as THREE from '../lib/three.module.js';
import { Input } from './input.js';
import { buildLevel } from './level.js';
import { Player } from './player.js';
import { Effects } from './effects.js';
import { EnemyManager } from './enemies.js';
import { WeaponSystem } from './weapon.js';
import { Hud } from './hud.js';
import { Sound } from './audio.js';

// ?test runs the game without pointer lock (handy for automated checks).
const TEST_MODE = new URLSearchParams(location.search).has('test');
const BEST_KEY = 'apex-shooter-best';

const canvas = document.getElementById('game');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true });
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
renderer.setSize(innerWidth, innerHeight);
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFShadowMap;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.25;
renderer.autoClear = false;

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(75, innerWidth / innerHeight, 0.05, 250);
scene.add(camera);

const input = new Input();
const sound = new Sound();
const hud = new Hud();
const level = buildLevel(scene);
const effects = new Effects(scene);
const player = new Player(camera, level, sound);
const enemies = new EnemyManager({ scene, level, player, effects, sound });
const weapons = new WeaponSystem({ camera, level, enemies, effects, sound, hud });

const $ = (id) => document.getElementById(id);
const overlays = { menu: $('menu'), pause: $('pause'), gameover: $('gameover') };
const lockHint = $('lock-hint');

const game = {
  state: 'menu', // menu | playing | paused | over
  score: 0,
  kills: 0,
  wave: 0,
  between: true,
  waveTimer: 0,
  best: Number(localStorage.getItem(BEST_KEY)) || 0,
};
$('best-score').textContent = game.best.toLocaleString();

let locked = false;

function showOverlay(name) {
  for (const [k, el] of Object.entries(overlays)) el.classList.toggle('hidden', k !== name);
}

function requestLock() {
  if (TEST_MODE) return;
  try {
    const p = canvas.requestPointerLock();
    if (p && p.catch) p.catch(() => {});
  } catch { /* ignored: user can click the canvas to retry */ }
}

function startGame() {
  sound.init();
  enemies.clear();
  effects.clear();
  player.reset();
  weapons.reset();
  hud.reset();
  Object.assign(game, { state: 'playing', score: 0, kills: 0, wave: 0, between: true, waveTimer: 2.5 });
  showOverlay(null);
  hud.show(true);
  hud.banner('GET READY', 'FIRST WAVE INCOMING', 2200);
  requestLock();
}

function pause() {
  if (game.state !== 'playing') return;
  game.state = 'paused';
  input.releaseAll();
  showOverlay('pause');
}

function resume() {
  sound.init();
  game.state = 'playing';
  showOverlay(null);
  requestLock();
}

function toMenu() {
  game.state = 'menu';
  enemies.clear();
  hud.show(false);
  $('best-score').textContent = game.best.toLocaleString();
  showOverlay('menu');
  if (document.pointerLockElement) document.exitPointerLock();
}

function gameOver() {
  game.state = 'over';
  input.releaseAll();
  const newBest = game.score > game.best;
  if (newBest) {
    game.best = game.score;
    localStorage.setItem(BEST_KEY, String(game.best));
  }
  $('go-score').textContent = game.score.toLocaleString();
  $('go-wave').textContent = game.wave;
  $('go-kills').textContent = game.kills;
  $('go-best').innerHTML = newBest ? '<b>NEW BEST SCORE!</b>' : `BEST SCORE: <b>${game.best.toLocaleString()}</b>`;
  setTimeout(() => {
    if (game.state !== 'over') return;
    hud.show(false);
    showOverlay('gameover');
    if (document.pointerLockElement) document.exitPointerLock();
  }, 1200);
}

$('play-btn').addEventListener('click', startGame);
$('again-btn').addEventListener('click', startGame);
$('resume-btn').addEventListener('click', resume);
$('quit-btn').addEventListener('click', toMenu);
$('menu-btn').addEventListener('click', toMenu);
canvas.addEventListener('click', () => {
  if (game.state === 'playing' && !locked) requestLock();
});

document.addEventListener('pointerlockchange', () => {
  locked = document.pointerLockElement === canvas;
  if (!locked) pause();
});
document.addEventListener('keydown', (e) => {
  if (e.code === 'KeyP' && game.state === 'playing') {
    if (document.pointerLockElement) document.exitPointerLock();
    else pause();
  }
});

// Game events
enemies.onKill = (enemy, head) => {
  const pts = enemy.cfg.score + (head ? 50 : 0);
  game.score += pts;
  game.kills++;
  hud.feed(`+${pts} ${head ? 'HEADSHOT' : enemy.type.toUpperCase()}`, head ? 'head' : '');
};
enemies.onPickup = () => hud.feed('+35 HEALTH', 'heal');
player.onDamage = (amount, src) => {
  let angle = null;
  if (src) {
    const dx = src.x - player.pos.x, dz = src.z - player.pos.z;
    const sin = Math.sin(player.yaw), cos = Math.cos(player.yaw);
    const right = dx * cos - dz * sin;
    const fwd = -dx * sin - dz * cos;
    angle = Math.atan2(right, fwd);
  }
  hud.damage(angle);
};

function updateWaves(dt) {
  if (game.between) {
    game.waveTimer -= dt;
    if (game.waveTimer <= 0) {
      game.wave++;
      game.between = false;
      enemies.startWave(game.wave);
      sound.wave();
      const sub = game.wave % 3 === 0 ? 'BRUTE INBOUND' : `${enemies.remaining} HOSTILES`;
      hud.banner(`WAVE ${game.wave}`, sub);
    }
  } else if (enemies.waveDone()) {
    const bonus = game.wave * 250;
    game.score += bonus;
    player.heal(25);
    game.between = true;
    game.waveTimer = 5;
    hud.banner('WAVE CLEARED', `+${bonus} BONUS · +25 HEALTH`, 3000);
    hud.feed(`+${bonus} WAVE BONUS`, 'bonus');
  }
}

let menuT = 0;
function update(dt) {
  if (input.wasPressed('KeyM')) hud.feed(sound.toggleMute() ? 'SOUND OFF' : 'SOUND ON');

  const running = game.state === 'playing' && (locked || TEST_MODE);
  lockHint.classList.toggle('hidden', !(game.state === 'playing' && !locked && !TEST_MODE));

  if (running) {
    player.update(dt, input, weapons.aiming);
    weapons.update(dt, input, player, true);
    enemies.update(dt);
    updateWaves(dt);
    if (!player.alive) gameOver();
  } else if (game.state === 'over') {
    enemies.update(dt);
    weapons.update(dt, input, player, false);
    // death cam: sink to the floor and tilt
    player.pitch += (0.6 - player.pitch) * Math.min(1, dt * 3);
    player.roll += (0.5 - player.roll) * Math.min(1, dt * 3);
    camera.position.y += (player.pos.y + 0.4 - camera.position.y) * Math.min(1, dt * 3);
    camera.rotation.set(player.pitch, player.yaw, player.roll);
  } else if (game.state === 'menu') {
    menuT += dt;
    camera.position.set(Math.sin(menuT * 0.08) * 32, 14, Math.cos(menuT * 0.08) * 32);
    camera.lookAt(0, 1, 0);
  }
  if (game.state !== 'paused') effects.update(dt);

  if (game.state === 'playing' || game.state === 'over') {
    hud.setHealth(player.health, player.maxHealth);
    hud.setStats({ score: game.score, kills: game.kills, wave: game.wave, remaining: enemies.remaining });
  }
  input.endFrame();
}

function render() {
  renderer.clear();
  renderer.render(scene, camera);
  if (game.state === 'playing' || game.state === 'paused') {
    renderer.clearDepth();
    renderer.render(weapons.vmScene, weapons.vmCamera);
  }
}

const timer = new THREE.Timer();
timer.connect(document);
renderer.setAnimationLoop((time) => {
  timer.update(time);
  const dt = Math.min(timer.getDelta(), 0.05);
  update(dt);
  render();
});

addEventListener('resize', () => {
  camera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix();
  weapons.resize(camera.aspect);
  renderer.setSize(innerWidth, innerHeight);
});

// Exposed for debugging in the browser console.
window.apex = { game, player, enemies, weapons, startGame };
