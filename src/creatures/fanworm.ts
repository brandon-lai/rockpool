// Fan worms in clusters on the walls and floor of the pool: feather dusters
// in leathery grey-brown tubes, their banded crowns spread like funnels, and
// red serpulids in chalky white tubes, each with a stopper on a stalk. The
// crowns sway in the water and bend hard in a surge. A touch, a hand sweeping
// past or a shadow falling across one snaps it into its tube in a blink, and
// its neighbours feel it go and follow, so a cluster goes off like dominoes.
// A few seconds later each peeks out, waits, and slowly unfurls again.

import { COUNTS } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, lerp, type Vec3 } from '../math';
import code from '../shaders/fanworm.wgsl?raw';
import { clearOf, footprints } from './footprints';
import { MOUTH, type Habitat, type Point, type Senses, type Species } from './habitat';
import type { SpeciesDef } from './registry';

type State = 'open' | 'snap' | 'hidden' | 'peek' | 'pause' | 'unfurl';

interface Worm {
  x: number;
  y: number;
  z: number;
  /** Which way the tube leaves the rock... */
  dir: Vec3;
  /** ...and which way its mouth (and the crown) faces. */
  axis: Vec3;
  /** Length of tube standing out of the rock. */
  tube: number;
  tubeR: number;
  /** Radius of the open crown. */
  crown: number;
  /** Radius it covers on the rock. */
  r: number;
  variety: number;
  seed: number;
  cluster: number;
  state: State;
  timer: number;
  /** 0 withdrawn into the tube, 1 all the way out. */
  out: number;
  /** 0 furled into a bundle, 1 spread wide. */
  open: number;
  /** Seconds until a snap felt from a neighbour (or a surge) arrives; < 0 none. */
  fuse: number;
  hideFor: number;
  /** A hand over it last frame (a shadow falls when one arrives). */
  shaded: boolean;
  twitch: number;
  flow: [number, number];
  near: { w: Worm; d: number }[];
}

const FLOATS = 20;
const RADIOLES = 32;
const SNAP = 0.08;
const PEEK = 0.45;
/** How far a snap is felt by the neighbours. */
const CHAIN = 0.25;
const SHADOW = 0.12;
const FAST_REACH = 0.3;

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 16, 10, true);
  for (let k = 0; k < RADIOLES; k++) gridPart(v, i, 1 + k, 12, 2);
  gridPart(v, i, 1 + RADIOLES, 3, 10, true);
  gridPart(v, i, 2 + RADIOLES, 8, 8, true);
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

const unit = (v: Vec3): Vec3 => {
  const l = Math.hypot(...v) || 1;
  return [v[0] / l, v[1] / l, v[2] / l];
};

class FanWorms implements Species {
  private all: Worm[] = [];

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    let left = kind.capacity;
    let cluster = 0;
    let tries = 0;
    while (left > 0 && tries++ < 12) {
      let n = Math.min(left, 3 + Math.floor(h.random() * 3));
      if (left - n > 0 && left - n < 3) n = left <= 5 ? left : left - 3;
      const placed = this.settle(n, cluster % 2, cluster);
      left -= placed;
      if (placed) cluster++;
    }
    for (const w of this.all) {
      w.near = this.all.filter((o) => o !== w && Math.hypot(o.x - w.x, o.z - w.z) < CHAIN).map((o) => ({ w: o, d: Math.hypot(o.x - w.x, o.z - w.z) }));
    }
    kind.count = this.all.length;
  }

  /** Snaps every worm within `reach` of a point into its tube. */
  snap(at: Point, reach = 0.15) {
    for (const w of this.all) if (Math.hypot(w.x - at[0], w.z - at[1]) < reach) this.trip(w);
  }

  touch(at: Point, strength: number) {
    const reach = 0.18 * clamp(strength, 0.7, 1.4);
    for (const w of this.all) {
      const d = Math.hypot(w.x - at[0], w.z - at[1]);
      // The ones only half out again are jumpier still.
      if (d < reach || (d < reach + 0.17 && w.state !== 'open')) this.trip(w);
    }
  }

  onSurge(size: number) {
    // The swell washes in from the sea: some clusters snap shut as it
    // reaches them, nearest the mouth first.
    const done = new Set<number>();
    for (const w of this.all) {
      if (done.has(w.cluster)) continue;
      done.add(w.cluster);
      if (this.h.random() > 0.45 * size) continue;
      const d = Math.hypot(w.x - MOUTH[0], w.z - MOUTH[1]);
      const fuse = 0.15 + d * 0.3 + this.h.random() * 0.3;
      if (w.fuse < 0 || w.fuse > fuse) w.fuse = fuse;
    }
  }

  update(dt: number, senses: Senses) {
    const h = this.h;
    const p = senses.pointer;
    const handIn = !!p && h.ground.height(p[0], p[1]) < 0;
    // Shadows only fall by day.
    const light = h.night < 0.6;
    for (const w of this.all) {
      const dh = handIn ? Math.hypot(p![0] - w.x, p![1] - w.z) : Infinity;
      const shaded = dh < SHADOW;
      const wary = w.state === 'peek' || w.state === 'pause' || w.state === 'unfurl';
      // A shadow falling across the crown, a hand sweeping by, or (while it
      // is only half out) any stir nearby sends it in.
      if (light && shaded && !w.shaded) this.trip(w);
      else if (senses.speed > 0.6 && dh < FAST_REACH) this.trip(w);
      else if (wary && senses.speed > 0.2 && dh < FAST_REACH) this.trip(w);
      w.shaded = shaded;
      // An octopus brushing past does it too.
      if (h.hunterNear(w.x, w.z)) this.trip(w);
      if (w.fuse >= 0) {
        w.fuse -= dt;
        if (w.fuse < 0) this.trip(w);
      }
      this.step(w, dt);

      // The surge bends the crowns over, to and fro as it sloshes about.
      const dx = w.x - MOUTH[0];
      const dz = w.z - MOUTH[1];
      const dm = Math.hypot(dx, dz) || 1;
      const push = h.surge * 0.9 * Math.max(0.35, 1 - dm / 3.2) * (0.3 + 0.7 * Math.sin(h.time * 1.9 + w.seed));
      w.flow = [(dx / dm) * push, (dz / dm) * push];
    }
    this.pack();
  }

  /** Something startled it: in it goes, and the neighbours feel it go. */
  private trip(w: Worm) {
    if (w.state === 'hidden') {
      w.timer = Math.max(w.timer, w.hideFor * 0.7);
      return;
    }
    if (w.state === 'snap') return;
    w.state = 'snap';
    w.fuse = -1;
    w.twitch = 1;
    w.hideFor = lerp(2.5, 6, this.h.random());
    for (const n of w.near) {
      const o = n.w;
      if (o.state === 'snap' || o.state === 'hidden') continue;
      const fuse = 0.045 + n.d * 0.9 + this.h.random() * 0.04;
      if (o.fuse < 0 || o.fuse > fuse) o.fuse = fuse;
    }
  }

  private step(w: Worm, dt: number) {
    const h = this.h;
    switch (w.state) {
      case 'open':
        w.out = Math.min(1, w.out + dt / 0.6);
        w.open = Math.min(1, w.open + dt / 1.5);
        break;
      case 'snap':
        // In, in less than a tenth of a second.
        w.out = Math.max(0, w.out - dt / SNAP);
        w.open = Math.max(0, w.open - dt / (SNAP * 0.6));
        if (w.out <= 0) {
          w.state = 'hidden';
          // They come out sooner at night, with no shadows to fear.
          w.timer = w.hideFor * (h.night > 0.5 ? 0.75 : 1);
        }
        break;
      case 'hidden':
        w.timer -= dt;
        if (w.timer <= 0) w.state = 'peek';
        break;
      case 'peek':
        // The tips of the furled crown edge out...
        w.out = Math.min(PEEK, w.out + (dt / 0.7) * PEEK);
        w.open = Math.min(0.1, w.open + dt / 0.7);
        if (w.out >= PEEK) {
          w.state = 'pause';
          w.timer = lerp(0.6, 1.2, h.random());
        }
        break;
      case 'pause':
        // ...wait half out...
        w.timer -= dt;
        if (w.timer <= 0) w.state = 'unfurl';
        break;
      case 'unfurl':
        // ...and then it rises and the crown slowly spreads.
        w.out = Math.min(1, w.out + (dt / 0.6) * (1 - PEEK));
        w.open = Math.min(1, w.open + dt / 1.5);
        if (w.out >= 1 && w.open >= 1) w.state = 'open';
        break;
    }
    w.twitch = Math.max(0, w.twitch - dt * 2.5);
  }

  /**
   * A cluster of `n` worms of one kind: on a wall or the floor under enough
   * water, below the anemones and clear of everything already settled.
   */
  private settle(n: number, variety: number, cluster: number) {
    const h = this.h;
    const g = h.ground;
    const steep = h.random() < 0.6;
    const spot = (strict: boolean, wantSteep: boolean | null) =>
      h.rockPoint(-0.42, -0.08, 3000, (x, z) => {
        if (!g.inPool(x, z, 0.07) || this.band(x, z)) return false;
        if (strict && !this.belowAnemones(x, z)) return false;
        const ny = g.normal(x, z, 0.04)[1];
        if (wantSteep === true && ny > 0.88) return false;
        if (wantSteep === false && ny < 0.88) return false;
        if (h.shelters.some((s) => Math.hypot(s[0] - x, s[1] - z) < 0.2)) return false;
        return clearOf(h, x, z, 0.12) && this.all.every((w) => Math.hypot(w.x - x, w.z - z) > 0.45);
      });
    let strict = true;
    let anchor = spot(true, steep) ?? spot(true, !steep);
    if (!anchor) {
      strict = false;
      anchor = spot(false, null);
    }
    if (!anchor) return 0;
    let placed = 0;
    for (let t = 0; t < 120 && placed < n; t++) {
      const a = h.random() * Math.PI * 2;
      const d = placed === 0 ? 0 : lerp(0.035, 0.11, h.random());
      const x = anchor[0] + Math.cos(a) * d;
      const z = anchor[1] + Math.sin(a) * d;
      if (strict && !this.belowAnemones(x, z)) continue;
      const w = this.worm(x, z, variety, cluster, anchor);
      if (!w) continue;
      this.all.push(w);
      footprints(h).push(w);
      placed++;
    }
    return placed;
  }

  /** One worm at (x, z), if it fits there. */
  private worm(x: number, z: number, variety: number, cluster: number, anchor: Point): Worm | null {
    const h = this.h;
    const g = h.ground;
    if (!g.inPool(x, z, 0.06) || this.band(x, z)) return null;
    const crown = variety === 0 ? lerp(0.026, 0.04, h.random()) : lerp(0.02, 0.028, h.random());
    if (!clearOf(h, x, z, crown * 0.6)) return null;
    if (this.all.some((o) => o.cluster === cluster && Math.hypot(o.x - x, o.z - z) < (o.crown + crown) * 0.85)) return null;
    const y = g.height(x, z);
    const n0 = g.normal(x, z, 0.03);
    // A clump splays out from the crevice it grew in, like a bunch of flowers.
    const ax = x - anchor[0];
    const az = z - anchor[1];
    const ad = Math.hypot(ax, az);
    const splay = ad > 0.01 ? Math.min(0.45, ad * 6) / ad : 0;
    const n = unit([n0[0] + ax * splay, n0[1], n0[2] + az * splay]);
    let dir: Vec3;
    let axis: Vec3;
    if (variety === 0) {
      // The feather duster's tube leaves the rock square to it, give or
      // take, and turns up into the water...
      dir = unit([n[0] + (h.random() - 0.5) * 0.3, n[1] + (h.random() - 0.5) * 0.15, n[2] + (h.random() - 0.5) * 0.3]);
      axis = unit([dir[0] + (h.random() - 0.5) * 0.4, dir[1] + lerp(0.6, 1.1, h.random()), dir[2] + (h.random() - 0.5) * 0.4]);
    } else {
      // ...the serpulid's creeps along it a way first, then rears up.
      const a = h.random() * Math.PI * 2;
      const raw: Vec3 = [Math.cos(a), 0, Math.sin(a)];
      const k = raw[0] * n[0] + raw[2] * n[2];
      const t = unit([raw[0] - n[0] * k, raw[1] - n[1] * k, raw[2] - n[2] * k]);
      dir = unit([n[0] * 0.3 + t[0], n[1] * 0.3 + t[1], n[2] * 0.3 + t[2]]);
      axis = unit([n[0] * 0.6 + t[0] * 0.35 + (h.random() - 0.5) * 0.3, n[1] * 0.6 + t[1] * 0.35 + lerp(0.4, 0.8, h.random()), n[2] * 0.6 + t[2] * 0.35 + (h.random() - 0.5) * 0.3]);
    }
    let tube = variety === 0 ? lerp(0.03, 0.06, h.random()) : lerp(0.04, 0.065, h.random());
    const tubeR = crown * (variety === 0 ? lerp(0.16, 0.2, h.random()) : lerp(0.17, 0.21, h.random()));
    // Keep the open crown under water and clear of the rock all round.
    const side = Math.sqrt(Math.max(0, 1 - axis[1] * axis[1]));
    for (let k = 0; ; k++) {
      const lipY = y + (dir[1] * 0.55 + axis[1] * 0.5) * tube;
      if (lipY + axis[1] * crown * 0.85 + side * crown < -0.015) break;
      if (k === 3) return null;
      tube *= 0.75;
    }
    const lip: Vec3 = [x + (dir[0] * 0.55 + axis[0] * 0.5) * tube, y + (dir[1] * 0.55 + axis[1] * 0.5) * tube, z + (dir[2] * 0.55 + axis[2] * 0.5) * tube];
    const ref: Vec3 = Math.abs(axis[1]) > 0.9 ? [1, 0, 0] : [0, 1, 0];
    const e1 = unit([axis[1] * ref[2] - axis[2] * ref[1], axis[2] * ref[0] - axis[0] * ref[2], axis[0] * ref[1] - axis[1] * ref[0]]);
    const e2: Vec3 = [axis[1] * e1[2] - axis[2] * e1[1], axis[2] * e1[0] - axis[0] * e1[2], axis[0] * e1[1] - axis[1] * e1[0]];
    for (let k = 0; k < 8; k++) {
      const a = (k / 8) * Math.PI * 2;
      const c = Math.cos(a) * crown * 0.95;
      const s = Math.sin(a) * crown * 0.95;
      const px = lip[0] + axis[0] * crown * 0.6 + e1[0] * c + e2[0] * s;
      const py = lip[1] + axis[1] * crown * 0.6 + e1[1] * c + e2[1] * s;
      const pz = lip[2] + axis[2] * crown * 0.6 + e1[2] * c + e2[2] * s;
      if (g.height(px, pz) > py - 0.004) return null;
    }
    // A tube creeping along the rock must not run into it.
    for (let k = 1; k <= 4; k++) {
      const u = 0.25 + k * 0.1875;
      const b1 = 2 * (1 - u) * u * 0.55;
      const b2 = u * u;
      const px = x + dir[0] * tube * (b1 + b2 * 0.55) + axis[0] * tube * 0.5 * b2;
      const py = y + dir[1] * tube * (b1 + b2 * 0.55) + axis[1] * tube * 0.5 * b2;
      const pz = z + dir[2] * tube * (b1 + b2 * 0.55) + axis[2] * tube * 0.5 * b2;
      if (g.height(px, pz) > py - tubeR * 0.3) return null;
    }
    return {
      x,
      y,
      z,
      dir,
      axis,
      tube,
      tubeR,
      crown,
      r: crown * 0.7,
      variety,
      seed: h.random() * 50,
      cluster,
      state: 'open',
      timer: 0,
      out: 1,
      open: 1,
      fuse: -1,
      hideFor: 4,
      shaded: false,
      twitch: 0,
      flow: [0, 0],
      near: [],
    };
  }

  /**
   * Out of reach of any anemone: they settle no deeper than 0.22 and their
   * tentacles spread ~0.15 around them, so no rock that shallow close by.
   * (Where the residents actually are isn't known when we spawn.)
   */
  private belowAnemones(x: number, z: number) {
    const g = this.h.ground;
    for (let k = 0; k < 16; k++) {
      const r = k < 8 ? 0.09 : 0.17;
      const a = ((k + (k < 8 ? 0 : 0.5)) / 8) * Math.PI * 2;
      if (g.height(x + Math.cos(a) * r, z + Math.sin(a) * r) > -0.215) return false;
    }
    return true;
  }

  /** Where the anemones settle: anything shallower than ~0.2, and slopes to ~0.24. */
  private band(x: number, z: number) {
    const g = this.h.ground;
    const y = g.height(x, z);
    return y > -0.2 || (y > -0.24 && g.normal(x, z, 0.05)[1] < 0.93);
  }

  private pack() {
    const out = this.kind.data;
    this.all.forEach((w, i) => {
      out.set(
        [
          w.x, w.y, w.z, w.tube,
          ...w.axis, w.crown,
          ...w.dir, w.variety,
          w.out, w.open, w.seed, w.twitch,
          w.flow[0], w.flow[1], w.tubeR, 0,
        ],
        i * FLOATS,
      );
    });
  }
}

export const fanWorms: SpeciesDef = {
  label: 'fanWorms',
  code,
  mesh,
  count: COUNTS.fanWorms,
  floats: FLOATS,
  make: (kind, habitat) => new FanWorms(kind, habitat),
};
