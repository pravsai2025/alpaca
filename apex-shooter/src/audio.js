// All sounds are synthesized with the Web Audio API, so the game needs no audio files.
export class Sound {
  constructor() {
    this.ctx = null;
    this.muted = false;
  }

  init() {
    if (this.ctx) {
      if (this.ctx.state === 'suspended') this.ctx.resume();
      return;
    }
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    this.ctx = new AC();
    this.master = this.ctx.createGain();
    this.master.gain.value = 0.5;
    this.master.connect(this.ctx.destination);
    const len = this.ctx.sampleRate;
    this.noiseBuf = this.ctx.createBuffer(1, len, this.ctx.sampleRate);
    const d = this.noiseBuf.getChannelData(0);
    for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1;
  }

  toggleMute() {
    this.muted = !this.muted;
    if (this.master) this.master.gain.value = this.muted ? 0 : 0.5;
    return this.muted;
  }

  get ok() { return this.ctx && this.ctx.state === 'running'; }

  env(gain, t, dur, peak) {
    gain.gain.setValueAtTime(0.0001, t);
    gain.gain.exponentialRampToValueAtTime(peak, t + 0.005);
    gain.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  }

  noise(dur, { freq = 2000, type = 'lowpass', q = 1, gain = 0.5, delay = 0, freqEnd = null } = {}) {
    if (!this.ok) return;
    const t = this.ctx.currentTime + delay;
    const src = this.ctx.createBufferSource();
    src.buffer = this.noiseBuf;
    const f = this.ctx.createBiquadFilter();
    f.type = type;
    f.Q.value = q;
    f.frequency.setValueAtTime(freq, t);
    if (freqEnd) f.frequency.exponentialRampToValueAtTime(freqEnd, t + dur);
    const g = this.ctx.createGain();
    this.env(g, t, dur, gain);
    src.connect(f).connect(g).connect(this.master);
    src.start(t, Math.random() * 0.5);
    src.stop(t + dur + 0.05);
  }

  tone(freq, dur, { type = 'sine', gain = 0.3, delay = 0, freqEnd = null } = {}) {
    if (!this.ok) return;
    const t = this.ctx.currentTime + delay;
    const o = this.ctx.createOscillator();
    o.type = type;
    o.frequency.setValueAtTime(freq, t);
    if (freqEnd) o.frequency.exponentialRampToValueAtTime(freqEnd, t + dur);
    const g = this.ctx.createGain();
    this.env(g, t, dur, gain);
    o.connect(g).connect(this.master);
    o.start(t);
    o.stop(t + dur + 0.05);
  }

  shoot(kind) {
    if (kind === 'shotgun') {
      this.noise(0.35, { freq: 1800, freqEnd: 300, gain: 0.9 });
      this.tone(90, 0.25, { type: 'square', gain: 0.35, freqEnd: 35 });
      this.tone(400, 0.05, { type: 'square', gain: 0.15, delay: 0.32 });
      this.tone(320, 0.05, { type: 'square', gain: 0.15, delay: 0.45 });
    } else {
      this.noise(0.12, { freq: 3000, freqEnd: 600, gain: 0.5 });
      this.tone(140, 0.1, { type: 'square', gain: 0.22, freqEnd: 50 });
    }
  }

  reload(duration) {
    this.tone(700, 0.04, { type: 'square', gain: 0.12 });
    this.noise(0.06, { freq: 3000, type: 'bandpass', gain: 0.3, delay: 0.15 });
    this.tone(500, 0.04, { type: 'square', gain: 0.12, delay: duration * 0.6 });
    this.tone(1100, 0.05, { type: 'square', gain: 0.15, delay: duration - 0.1 });
  }

  empty() { this.tone(300, 0.04, { type: 'square', gain: 0.1 }); }
  swap() { this.noise(0.08, { freq: 2500, type: 'bandpass', gain: 0.25 }); }
  hit(head) { this.tone(head ? 1800 : 1300, 0.06, { type: 'triangle', gain: 0.18 }); }
  kill() {
    this.tone(900, 0.08, { type: 'triangle', gain: 0.2 });
    this.tone(1500, 0.12, { type: 'triangle', gain: 0.2, delay: 0.06 });
  }

  enemyShot(dist) {
    const g = Math.max(0.03, 0.18 - dist * 0.003);
    this.tone(700, 0.15, { type: 'sawtooth', gain: g, freqEnd: 180 });
  }

  enemyDeath() {
    this.noise(0.5, { freq: 1200, freqEnd: 100, type: 'bandpass', q: 0.8, gain: 0.6 });
    this.tone(220, 0.4, { type: 'sawtooth', gain: 0.12, freqEnd: 40 });
  }

  spawn() { this.tone(200, 0.5, { type: 'sine', gain: 0.08, freqEnd: 800 }); }

  hurt() {
    this.noise(0.2, { freq: 700, gain: 0.5 });
    this.tone(180, 0.2, { type: 'square', gain: 0.15, freqEnd: 70 });
  }

  pickup() {
    this.tone(600, 0.1, { gain: 0.2 });
    this.tone(900, 0.1, { gain: 0.2, delay: 0.08 });
    this.tone(1300, 0.15, { gain: 0.2, delay: 0.16 });
  }

  wave() {
    [330, 440, 660].forEach((f, i) => this.tone(f, 0.25, { type: 'triangle', gain: 0.18, delay: i * 0.12 }));
  }

  jump() { this.noise(0.08, { freq: 900, gain: 0.08 }); }
  land() { this.noise(0.1, { freq: 400, gain: 0.25 }); }
  step() { this.noise(0.05, { freq: 600, gain: 0.07 }); }
}
