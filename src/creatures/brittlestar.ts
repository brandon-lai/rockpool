// Brittle stars: the spiny Ophiothrix, banded red, purple and white, and
// Ophiocoma, with a near-black disc and brown and cream arms. By day they
// wedge into crevices with only an arm or two out; at night they come out
// into the open, and the spiny ones hold arms up into the water to catch
// what drifts past. They row along with one arm leading and the pairs beside
// it pulling like oars, bolt for cover when touched, lift an arm to a still
// hand, grip the rock in a surge, and keep clear of the octopus.

import { COUNTS, MESH } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, wrapAngle } from '../math';
import code from '../shaders/brittlestar.wgsl?raw';
import { clearOf } from './footprints';
import type { Habitat, Point, Senses, Species } from './habitat';
import type { SpeciesDef } from './registry';
import { EYES, inView } from './slug';

type Mode = 'hide' | 'out' | 'feed' | 'home' | 'flee' | 'tuck';

interface Star {
  x: number;
  y: number;
  z: number;
  /** The angle of arm 0. */
  spin: number;
  heading: number;
  /** The leading arm, eased between arms when it changes. */
  lead: number;
  R: number;
  La: number;
  variety: number;
  seed: number;
  mode: Mode;
  timer: number;
  den: Point;
  /** The way into the crevice. */
  denDir: number;
  target: Point;
  speed: number;
  phase: number;
  row: number;
  writhe: number;
  raise: number;
  tuck: number;
  curArm: number;
  cur: number;
  aim: number;
  grip: number;
  gripFor: number;
  hide: number;
  bob: number;
  wave: number;
}

const FLOATS = 24;
const GAP = (Math.PI * 2) / 5;
/** Disc radius and arm length over disc diameter: spiny, then dark. */
const RADII: [number, number][] = [
  [0.01, 0.015],
  [0.0125, 0.0175],
];
const SPANS: [number, number][] = [
  [5, 6],
  [4, 5],
];
/** Night is from dusk on. */
const NIGHT = 0.4;
const AT = 0.02;

const mod5 = (k: number) => ((k % 5) + 5) % 5;
const dist = (o: Star, p: Point) => Math.hypot(p[0] - o.x, p[1] - o.z);

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 4, 25, true); // disc
  for (let k = 1; k <= 5; k++) gridPart(v, i, k, 42, 5, true); // arms
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

class BrittleStars implements Species {
  private all: Star[] = [];
  private started = false;

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const g = h.ground;
    for (let k = 0; k < kind.capacity; k++) {
      const variety = k % 2;
      const den = this.findDen();
      const denDir = this.uphill(den);
      const R = lerp(...RADII[variety], h.random());
      this.all.push({
        x: den[0],
        y: g.height(...den),
        z: den[1],
        spin: denDir + (h.random() - 0.5) * 0.3,
        heading: denDir,
        lead: 0,
        R,
        La: 2 * R * lerp(...SPANS[variety], h.random()),
        variety,
        seed: h.random() * 50,
        mode: 'hide',
        timer: h.random() * 20,
        den,
        denDir,
        target: den,
        speed: 0,
        phase: h.random() * 6,
        row: 0,
        writhe: h.random() * 20,
        raise: 0,
        tuck: 0,
        curArm: 0,
        cur: 0,
        aim: 0,
        grip: 0,
        gripFor: 0,
        hide: 1,
        bob: 0,
        wave: 0,
      });
    }
  }

  /**
   * A crevice: a nook with rock rising round most of it, in view over the
   * rim, and deep enough to be below where the anemones cling.
   */
  private findDen(): Point {
    const h = this.h;
    const g = h.ground;
    for (let pass = 0; pass < 4; pass++) {
      for (let t = 0; t < 500; t++) {
        const p = h.poolPoint(pass < 2 ? 0.22 : 0.08, 0.5, 1);
        if (!p || h.walls(p[0], p[1], 0.09, 0.04) < (pass < 3 ? 3 : 2) || (pass < 3 && !clearOf(h, p[0], p[1], 0.08))) continue;
        if (this.all.some((o) => Math.hypot(o.den[0] - p[0], o.den[1] - p[1]) < 0.4)) continue;
        if (pass < 2 && !EYES.slice(0, 2 - pass).every((eye) => inView(g, p[0], p[1], eye))) continue;
        return p;
      }
    }
    return h.poolPoint(0.06) ?? [0, 0.5];
  }

  /** The way the rock rises most steeply round a point: into the crevice. */
  private uphill(p: Point) {
    const g = this.h.ground;
    const h0 = g.height(p[0], p[1]);
    let sx = 0;
    let sz = 0;
    for (let a = 0; a < 16; a++) {
      const ang = (a / 16) * Math.PI * 2;
      const rise = Math.max(0, g.height(p[0] + Math.cos(ang) * 0.08, p[1] + Math.sin(ang) * 0.08) - h0);
      sx += Math.cos(ang) * rise;
      sz += Math.sin(ang) * rise;
    }
    return Math.atan2(sz, sx);
  }

  /** Open, level rock near the den to feed on, deep enough for raised arms. */
  private findSpot(o: Star): Point | null {
    const h = this.h;
    const g = h.ground;
    const deep = o.variety === 0 ? o.La * 0.9 + 0.02 : 0.04;
    for (let t = 0; t < 200; t++) {
      const a = h.random() * Math.PI * 2;
      const d = lerp(0.12, 0.4, h.random());
      const x = o.den[0] + Math.cos(a) * d;
      const z = o.den[1] + Math.sin(a) * d;
      if (!g.inPool(x, z, deep) || g.normal(x, z, 0.05)[1] < 0.85 || h.walls(x, z, 0.12, 0.04) > 1 || !clearOf(h, x, z, o.La * 0.6)) continue;
      if (h.clearRun(o.den[0], o.den[1], a, d, 0.02) < d - 0.05) continue;
      if (this.all.some((q) => q !== o && Math.hypot(q.target[0] - x, q.target[1] - z) < 0.25)) continue;
      return [x, z];
    }
    return null;
  }

  /** The nearest nook away from a threat, or else the most open way out. */
  private findCover(o: Star, from: Point): Point {
    const h = this.h;
    const g = h.ground;
    const away = Math.atan2(o.z - from[1], o.x - from[0]);
    let best: Point | null = null;
    let score = Infinity;
    const consider = (p: Point) => {
      const d = dist(o, p);
      if (d < 0.08 || d > 0.6) return;
      const a = Math.atan2(p[1] - o.z, p[0] - o.x);
      if (Math.cos(a - away) < 0.1 || h.clearRun(o.x, o.z, a, d, 0.02) < d - 0.05) return;
      const sc = d - Math.hypot(p[0] - from[0], p[1] - from[1]) * 0.5;
      if (sc < score) {
        score = sc;
        best = p;
      }
    };
    for (const s of h.shelters) consider(s);
    for (let t = 0; t < 80; t++) {
      const a = away + (h.random() - 0.5) * 2.6;
      const d = lerp(0.1, 0.6, h.random());
      const p: Point = [o.x + Math.cos(a) * d, o.z + Math.sin(a) * d];
      if (g.inPool(p[0], p[1], 0.04) && h.walls(p[0], p[1], 0.09, 0.04) >= 3) consider(p);
    }
    if (best) {
      o.den = best;
      o.denDir = this.uphill(best);
      return best;
    }
    return h.escape(o.x, o.z, from, 0.02, 0.15, 0.6);
  }

  get curious() {
    return this.all.some((o) => o.cur > 0.5);
  }

  touch(at: Point, strength: number) {
    for (const o of this.all) {
      if (dist(o, at) < 0.3 * Math.max(strength, 0.6) + o.La * 0.3) this.alarm(o, at);
    }
  }

  onSurge(size: number) {
    for (const o of this.all) o.gripFor = Math.max(o.gripFor, 2 + size * 4);
  }

  update(dt: number, senses: Senses) {
    const h = this.h;
    const g = h.ground;
    const p = senses.pointer;
    const night = senses.night > NIGHT;
    const handStill = !!p && senses.stillFor > 1.2 && g.height(p[0], p[1]) < -0.02;

    // Woken at night: they are already out feeding.
    if (!this.started) {
      this.started = true;
      if (night) {
        for (const o of this.all) {
          const spot = this.findSpot(o);
          if (!spot) continue;
          [o.x, o.z] = spot;
          o.y = g.height(...spot);
          o.target = spot;
          o.mode = 'feed';
          o.timer = lerp(10, 40, h.random());
          o.hide = 0;
          o.raise = o.variety === 0 ? 1 : 0;
          o.spin = h.random() * Math.PI * 2;
        }
      }
    }

    for (const o of this.all) {
      const dHand = p ? Math.hypot(p[0] - o.x, p[1] - o.z) : Infinity;
      if (p && senses.speed > 0.6 && dHand < 0.3 + o.La * 0.3) this.alarm(o, p);
      const hunter = h.hunterNear(o.x, o.z, 0.12 + o.La * 0.5);
      if (hunter) this.alarm(o, [hunter.x, hunter.z]);

      const atDen = dist(o, o.den) < AT * 1.5;
      let row = 0;
      let pace = 0;
      let rate = 0.8;
      let raise = 0;
      let tuck = 0;
      let hide = 0;
      switch (o.mode) {
        case 'hide':
          hide = 1;
          if (!atDen) {
            this.go(o, 'home', o.den);
          } else if (night) {
            o.timer -= dt;
            if (o.timer <= 0) {
              const spot = this.findSpot(o);
              if (spot) this.go(o, 'out', spot);
              else o.timer = 20;
            }
          }
          break;
        case 'out':
        case 'home':
        case 'flee': {
          row = 1;
          const flee = o.mode === 'flee';
          pace = flee ? 0.08 : o.mode === 'home' ? 0.035 : 0.03;
          rate = flee ? 1.5 : 0.8;
          o.timer -= dt;
          if (dist(o, o.target) < AT || o.timer <= 0) {
            const home = dist(o, o.den) < AT * 2;
            if (flee) {
              o.mode = 'tuck';
              o.timer = lerp(4, 8, h.random());
            } else if (home) {
              o.mode = 'hide';
              o.timer = lerp(20, 60, h.random());
            } else if (night) {
              o.mode = 'feed';
              o.timer = lerp(20, 45, h.random());
            } else {
              this.go(o, 'home', o.den);
            }
          }
          break;
        }
        case 'feed':
          raise = o.variety === 0 ? 1 : 0;
          o.timer -= dt;
          if (!night) {
            this.go(o, 'home', o.den);
          } else if (o.timer <= 0) {
            const spot = h.random() < 0.6 ? this.findSpot(o) : null;
            if (spot) this.go(o, 'out', spot);
            else o.timer = lerp(20, 45, h.random());
          }
          break;
        case 'tuck':
          tuck = 1;
          hide = atDen ? 1 : 0;
          o.timer -= dt;
          if (o.timer <= 0) {
            if (atDen) {
              o.mode = 'hide';
              o.timer = lerp(15, 40, h.random());
            } else {
              this.go(o, 'home', o.den);
            }
          }
          break;
      }

      // A still hand near one sitting quietly: the nearest arm lifts and
      // waves toward it.
      let cur = 0;
      if (handStill && (o.mode === 'hide' || o.mode === 'feed') && dHand < 0.3 + o.La) {
        const ha = Math.atan2(p![1] - o.z, p![0] - o.x);
        if (o.cur < 0.05) o.curArm = mod5(Math.round((ha - o.spin) / GAP));
        o.aim = clamp(wrapAngle(ha - o.spin - o.curArm * GAP), -0.8, 0.8);
        cur = 1;
      }

      // A surge: arms flat and gripping.
      o.gripFor = Math.max(0, o.gripFor - dt);
      const grip = o.gripFor > 0 || senses.surge > 0.25 ? 1 : 0;

      // Rowing: heading for the target round walls, the disc turning so the
      // arm nearest the way ahead leads.
      if (row) {
        const want = Math.atan2(o.target[1] - o.z, o.target[0] - o.x);
        const way = h.clearWay(o.x, o.z, want, 0.06, 0.02);
        o.heading = wrapAngle(o.heading + clamp(wrapAngle(way - o.heading), -2.5 * dt, 2.5 * dt));
      }
      if (o.row > 0.05) {
        const lead = mod5(Math.round((o.heading - o.spin) / GAP));
        const turn = wrapAngle(o.heading - lead * GAP - o.spin);
        o.spin = wrapAngle(o.spin + clamp(turn, -0.6 * dt, 0.6 * dt));
        let dl = lead - o.lead;
        dl -= 5 * Math.round(dl / 5);
        o.lead = mod5(o.lead + dl * damp(4, dt));
      } else if (o.mode === 'hide' && o.cur < 0.05) {
        // Settled in: an arm reaches back into the crevice.
        const k = mod5(Math.round((o.denDir - o.spin) / GAP));
        const turn = wrapAngle(o.denDir - k * GAP - o.spin);
        o.spin = wrapAngle(o.spin + clamp(turn, -0.3 * dt, 0.3 * dt));
      }
      o.phase = (o.phase + dt * Math.PI * 2 * rate) % (Math.PI * 4);
      o.speed = pace * (0.25 + 1.5 * Math.max(0, Math.sin(o.phase))) * o.row * (1 - 0.7 * o.grip);
      const step = o.speed * dt;
      const nx = o.x + Math.cos(o.heading) * step;
      const nz = o.z + Math.sin(o.heading) * step;
      if (g.inPool(nx, nz, 0.015)) {
        o.x = nx;
        o.z = nz;
      }

      o.row = lerp(o.row, row, damp(row > o.row ? 3 : 2, dt));
      o.raise = lerp(o.raise, raise * (1 - grip), damp(raise > o.raise ? 0.5 : 2.5, dt));
      o.tuck = lerp(o.tuck, tuck, damp(tuck > o.tuck ? 5 : 0.6, dt));
      o.hide = lerp(o.hide, hide, damp(hide > o.hide ? 1.2 : 2, dt));
      o.cur = lerp(o.cur, cur, damp(cur > o.cur ? 1.5 : 1, dt));
      o.grip = lerp(o.grip, grip, damp(grip > o.grip ? 5 : 0.8, dt));
      o.writhe = (o.writhe + dt * (0.7 + 0.5 * o.row) * (1 - 0.7 * o.grip) * (night ? 1.25 : 1)) % (Math.PI * 10);
      o.wave = (o.wave + dt * 3) % (Math.PI * 20);
      o.bob = o.row * 0.25 * o.R * Math.max(0, Math.sin(o.phase));
      o.y = lerp(o.y, g.height(o.x, o.z), damp(8, dt));
    }
    this.pack();
  }

  private go(o: Star, mode: Mode, target: Point) {
    o.mode = mode;
    o.target = target;
    o.timer = 8 + dist(o, target) / 0.01;
  }

  /** Touched, a fast hand or a hunter: bolt for cover and pull the arms in. */
  private alarm(o: Star, from: Point) {
    if (o.mode === 'tuck') {
      o.timer = Math.max(o.timer, 4);
      return;
    }
    if (o.mode === 'flee') return;
    if (dist(o, o.den) < AT * 1.5) {
      o.mode = 'tuck';
      o.timer = lerp(4, 8, this.h.random());
      return;
    }
    const toDen = Math.atan2(o.den[1] - o.z, o.den[0] - o.x);
    const toThreat = Math.atan2(from[1] - o.z, from[0] - o.x);
    const dDen = dist(o, o.den);
    const blocked = Math.abs(wrapAngle(toDen - toThreat)) < 0.9 && dist(o, from) < dDen + 0.1;
    const target = dDen < 0.8 && !blocked ? o.den : this.findCover(o, from);
    o.mode = 'flee';
    o.target = target;
    o.timer = 2 + dist(o, target) / 0.04;
  }

  private pack() {
    const out = this.kind.data;
    this.all.forEach((o, i) => {
      out.set(
        [
          o.x, o.y, o.z, o.spin,
          o.aim, 0, 0, o.R,
          o.variety, o.seed, o.lead, o.phase,
          o.row, o.writhe, o.raise, o.tuck,
          o.curArm, o.cur, o.grip, o.La,
          o.denDir, o.hide, o.bob, o.wave,
        ],
        i * FLOATS,
      );
    });
  }
}

export const brittleStars: SpeciesDef = {
  label: 'brittleStars',
  code: `const STAR_GRID = vec2f(${MESH.terrain[0]}.0, ${MESH.terrain[1]}.0);\n${code}`,
  mesh,
  count: COUNTS.brittleStars,
  floats: FLOATS,
  make: (kind, habitat) => new BrittleStars(kind, habitat),
};
