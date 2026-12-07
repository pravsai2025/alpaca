const $ = (id) => document.getElementById(id);

export class Hud {
  constructor() {
    this.root = $('hud');
    this.el = {
      crosshair: $('crosshair'), hitmarker: $('hitmarker'), vignette: $('damage-vignette'), lowHp: $('low-health'),
      indicator: $('dmg-indicator'), score: $('score'), kills: $('kills'), wave: $('wave'), left: $('enemies-left'),
      banner: $('banner'), bannerSub: $('banner-sub'), feed: $('feed'), hpNum: $('health-num'), hpFill: $('health-fill'),
      weapon: $('weapon-name'), ammoCur: $('ammo-cur'), ammoMax: $('ammo-max'), reload: $('reload-hint'),
      slots: document.querySelectorAll('.slot'),
    };
    this.hitT = null;
    this.bannerT = null;
    this.indicatorT = null;
  }

  show(on) { this.root.classList.toggle('hidden', !on); }

  setStats({ score, kills, wave, remaining }) {
    this.el.score.textContent = score.toLocaleString();
    this.el.kills.textContent = kills;
    this.el.wave.textContent = wave > 0 ? `WAVE ${wave}` : 'GET READY';
    this.el.left.textContent = `${remaining} HOSTILE${remaining === 1 ? '' : 'S'}`;
  }

  setHealth(hp, max) {
    const pct = Math.max(0, hp / max);
    this.el.hpNum.textContent = Math.ceil(hp);
    this.el.hpFill.style.width = `${pct * 100}%`;
    this.el.hpFill.classList.toggle('low', pct < 0.3);
    this.el.lowHp.style.opacity = pct < 0.35 ? String((0.35 - pct) * 2.4) : '0';
  }

  setAmmo(cur, max, name, reloading, slot) {
    this.el.weapon.textContent = name;
    this.el.ammoCur.textContent = cur;
    this.el.ammoMax.textContent = `/ ${max}`;
    this.el.ammoCur.classList.toggle('low', cur <= Math.ceil(max * 0.25));
    this.el.reload.textContent = reloading ? 'RELOADING…' : cur === 0 ? 'PRESS R TO RELOAD' : '';
    this.el.slots.forEach((s, i) => s.classList.toggle('active', i === slot));
  }

  setCrosshair(spread, aim) {
    const gap = 6 + spread * 500;
    this.el.crosshair.style.setProperty('--gap', `${gap}px`);
    this.el.crosshair.style.opacity = String(1 - aim * 0.85);
  }

  hitmarker(kill, head) {
    const h = this.el.hitmarker;
    h.className = kill ? 'show kill' : head ? 'show head' : 'show';
    clearTimeout(this.hitT);
    this.hitT = setTimeout(() => { h.className = ''; }, kill ? 260 : 120);
  }

  damage(angleRad) {
    const v = this.el.vignette;
    v.classList.remove('flash');
    void v.offsetWidth; // restart animation
    v.classList.add('flash');
    if (angleRad !== null) {
      const ind = this.el.indicator;
      ind.style.transform = `translate(-50%, -50%) rotate(${angleRad}rad)`;
      ind.classList.add('show');
      clearTimeout(this.indicatorT);
      this.indicatorT = setTimeout(() => ind.classList.remove('show'), 700);
    }
  }

  banner(text, sub = '', ms = 2200) {
    this.el.banner.textContent = text;
    this.el.bannerSub.textContent = sub;
    const wrap = this.el.banner.parentElement;
    wrap.classList.add('show');
    clearTimeout(this.bannerT);
    this.bannerT = setTimeout(() => wrap.classList.remove('show'), ms);
  }

  feed(text, cls = '') {
    const d = document.createElement('div');
    d.className = `feed-item ${cls}`;
    d.textContent = text;
    this.el.feed.prepend(d);
    while (this.el.feed.children.length > 5) this.el.feed.lastChild.remove();
    setTimeout(() => d.remove(), 2500);
  }

  reset() {
    this.el.feed.replaceChildren();
    this.el.banner.parentElement.classList.remove('show');
    this.el.indicator.classList.remove('show');
  }
}
