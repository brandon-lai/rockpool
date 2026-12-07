// Sea slugs: a Spanish shawl, a blue-and-gold chromodorid, a sea lemon, an
// opalescent nudibranch and a big sea hare. They glide slowly over the rock
// on a rippling foot, heads swinging and horns tasting the water. Touched,
// they pull their horns and gills in and shrink into a lump; the Spanish
// shawl lifts off and swims away, flexing side to side; the sea hare inks a
// purple cloud and flaps its wings. They turn their horns to a still hand,
// cling flat in a surge, and roam more at night.

import { COUNTS, MESH } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, wrapAngle, type Vec3 } from '../math';
import code from '../shaders/slug.wgsl?raw';
import { clearOf, footprints, stepClear } from './footprints';
import type { Habitat, Point, Senses, Species } from './habitat';
import type { SpeciesDef } from './registry';

type Mode = 'glide' | 'rest' | 'curious' | 'retract' | 'swim' | 'flee';

interface Slug {
  x: number;
  y: number;
  z: number;
  heading: number;
  up: Vec3;
  L: number;
  variety: number;
  seed: number;
  mode: Mode;
  timer: number;
  speed: number;
  turn: number;
  avoid: number;
  away: number;
  bend: number;
  swing: number;
  swingPhase: number;
  contract: number;
  rhino: number;
  gills: number;
  lift: number;
  swim: number;
  swimPhase: number;
  flap: number;
  flapPhase: number;
  glide: number;
  lookAngle: number;
  look: number;
  sway: number;
  cling: number;
  clingFor: number;
  flare: number;
  breathe: number;
  inkedAt: number;
  puffs: number;
  puffTimer: number;
}

const FLOATS = 28;
/** Spanish shawl, chromodorid, sea lemon, opalescent, sea hare. */
const LENGTHS: [number, number][] = [
  [0.05, 0.07],
  [0.05, 0.08],
  [0.06, 0.08],
  [0.04, 0.06],
  [0.16, 0.22],
];
const SPEEDS = [0.013, 0.01, 0.008, 0.014, 0.018];
/** The order they spawn in, so a smaller pool still gets the showiest. */
const SPAWN = [4, 0, 1, 2, 3];
const MIN_DEPTH = 0.03;
/** Where the camera sits by default: the wide view, then the tall one. */
export const EYES: Vec3[] = [
  [0, 5.42, 3.79],
  [2.81, 5.76, 0.25],
];

/** Can this eye see the rock here, or does the rim get in the way? */
export function inView(g: Habitat['ground'], x: number, z: number, eye: Vec3) {
  const y = g.height(x, z) + 0.01;
  const d: Vec3 = [eye[0] - x, eye[1] - y, eye[2] - z];
  const len = Math.hypot(...d);
  for (let s = 0.03; s < len; s += 0.03) {
    const t = s / len;
    const ry = y + d[1] * t;
    if (ry > 0.6) return true;
    if (g.height(x + d[0] * t, z + d[2] * t) > ry) return false;
  }
  return true;
}

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 38, 20, true); // body
  gridPart(v, i, 1, 2, 44, true); // foot
  for (let k = 2; k <= 3; k++) gridPart(v, i, k, 9, 6); // rhinophores
  for (let k = 4; k <= 5; k++) gridPart(v, i, k, 7, 5); // oral tentacles
  for (let k = 6; k <= 53; k++) gridPart(v, i, k, 4, 5, true); // cerata or gills
  for (let k = 54; k <= 55; k++) gridPart(v, i, k, 10, 6); // parapodia
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

class Slugs implements Species {
  private all: Slug[] = [];

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const g = h.ground;
    for (let k = 0; k < kind.capacity; k++) {
      const variety = SPAWN[k % SPAWN.length];
      const site = this.site(variety === 4);
      const [lo, hi] = LENGTHS[variety];
      const glide = h.random() < 0.6;
      this.all.push({
        x: site[0],
        y: g.height(...site),
        z: site[1],
        heading: h.random() * Math.PI * 2,
        up: g.normal(site[0], site[1], 0.05),
        L: lerp(lo, hi, h.random()),
        variety,
        seed: h.random() * 50,
        mode: glide ? 'glide' : 'rest',
        timer: glide ? 10 + h.random() * 20 : 2 + h.random() * 8,
        speed: 0,
        turn: 0,
        avoid: 0,
        away: 0,
        bend: 0,
        swing: 0,
        swingPhase: h.random() * 6,
        contract: 0,
        rhino: 1,
        gills: 1,
        lift: 0,
        swim: 0,
        swimPhase: 0,
        flap: 0,
        flapPhase: 0,
        glide: h.random() * 6,
        lookAngle: 0,
        look: 0,
        sway: 0,
        cling: 0,
        clingFor: 0,
        flare: 0,
        breathe: h.random() * 6,
        inkedAt: -100,
        puffs: 0,
        puffTimer: 0,
      });
    }
  }

  /** Somewhere open to glide, clear of the others and in view over the rim. */
  private site(hare: boolean): Point {
    const h = this.h;
    const g = h.ground;
    for (let pass = 0; pass < 3; pass++) {
      for (let t = 0; t < 300; t++) {
        const p = h.poolPoint(hare ? 0.07 : 0.04, hare ? 0.35 : 0.26, 1);
        if (!p || g.normal(p[0], p[1], 0.05)[1] < 0.88 || !clearOf(h, p[0], p[1], hare ? 0.12 : 0.06)) continue;
        if (this.all.some((o) => Math.hypot(o.x - p[0], o.z - p[1]) < 0.35)) continue;
        if (pass < 2 && !EYES.slice(0, 2 - pass).every((eye) => inView(g, p[0], p[1], eye))) continue;
        return p;
      }
    }
    return h.poolPoint(0.05) ?? [0, 0.5];
  }

  get curious() {
    return this.all.some((o) => o.mode === 'curious' && o.look > 0.5);
  }

  touch(at: Point, strength: number) {
    for (const o of this.all) {
      if (Math.hypot(o.x - at[0], o.z - at[1]) < 0.15 * Math.max(strength, 0.6) + o.L * 0.5) this.disturb(o, at, true);
    }
  }

  onSurge(size: number) {
    for (const o of this.all) o.clingFor = Math.max(o.clingFor, 2 + size * 4);
  }

  update(dt: number, senses: Senses) {
    const h = this.h;
    const g = h.ground;
    const p = senses.pointer;
    const night = senses.night;
    const handStill = !!p && senses.stillFor > 1.2 && g.height(p[0], p[1]) < -0.03;

    for (const o of this.all) {
      const calm = o.mode === 'glide' || o.mode === 'rest' || o.mode === 'curious';
      const dHand = p ? Math.hypot(p[0] - o.x, p[1] - o.z) : Infinity;
      if (p && calm && senses.speed > 0.6 && dHand < 0.2 + o.L * 0.5) this.disturb(o, p, false);
      const hunter = calm ? h.hunterNear(o.x, o.z, o.L * 0.3) : null;
      if (hunter) this.disturb(o, [hunter.x, hunter.z], false);

      // A still hand close by: it turns its head and horns to it.
      if (handStill && (o.mode === 'glide' || o.mode === 'rest') && dHand < 0.35 + o.L * 0.5) {
        o.mode = 'curious';
      } else if (o.mode === 'curious' && !(handStill && dHand < 0.45 + o.L * 0.5)) {
        o.mode = 'glide';
        o.timer = 8 + h.random() * 10;
      }

      let speed = 0;
      let contract = 0;
      let rhino = 1;
      let gills = 1;
      let lift = 0;
      let swim = 0;
      let flap = 0;
      let look = 0;
      let steerTo: number | null = null;
      let turnRate = 0.5;
      const pace = SPEEDS[o.variety] * (1 + 0.4 * night);

      switch (o.mode) {
        case 'glide':
          speed = pace;
          o.timer -= dt;
          if (o.timer <= 0) {
            o.mode = 'rest';
            o.timer = lerp(4, 12, h.random()) * (1 - 0.5 * night);
          }
          break;
        case 'rest':
          gills = 0.9 + 0.1 * Math.sin(o.breathe * 0.7);
          o.timer -= dt;
          if (o.timer <= 0) {
            o.mode = 'glide';
            o.timer = lerp(15, 40, h.random()) * (1 + 0.6 * night);
          }
          break;
        case 'curious': {
          const a = Math.atan2(p![1] - o.z, p![0] - o.x);
          o.lookAngle = a;
          look = 1;
          steerTo = a;
          turnRate = 0.4;
          if (dHand > o.L * 0.7 + 0.04) speed = pace * 0.8;
          break;
        }
        case 'retract':
          contract = 1;
          rhino = 0;
          gills = 0;
          o.timer -= dt;
          if (o.timer <= 0) {
            o.mode = 'rest';
            o.timer = 5 + h.random() * 5;
          }
          break;
        case 'swim':
          // The Spanish shawl lifts off and swims, bending head to tail
          // one way and then the other.
          swim = 1;
          lift = 0.028;
          rhino = 0.7;
          speed = 0.035;
          steerTo = h.clearWay(o.x, o.z, o.away, 0.08, 0.04);
          turnRate = 0.8;
          o.timer -= dt;
          if (o.timer <= 0) {
            o.mode = 'rest';
            o.timer = 6 + h.random() * 5;
          }
          break;
        case 'flee':
          // The sea hare rows off on its wings.
          flap = 1;
          lift = 0.03;
          contract = 0.3;
          rhino = 0.35;
          speed = 0.05;
          steerTo = h.clearWay(o.x, o.z, o.away, o.L * 0.6, 0.06);
          turnRate = 0.9;
          o.timer -= dt;
          if (o.timer <= 0) {
            o.mode = 'rest';
            o.timer = 6 + h.random() * 6;
          }
          break;
      }

      // A surge: it clamps down flat and rides it out.
      o.clingFor = Math.max(0, o.clingFor - dt);
      const cling = o.clingFor > 0 || senses.surge > 0.25 ? 1 : 0;
      if (cling && o.mode !== 'swim' && o.mode !== 'flee') {
        rhino = Math.min(rhino, 0.5);
        gills = Math.min(gills, 0.6);
      }
      speed *= 1 - o.cling;

      // Steering: a slow wander, away from shallows, walls and each other.
      let omega = 0;
      if (o.mode === 'glide') {
        // A wide, lazy wander: a slug's path curves over a body length or two.
        const lazy = Math.min(1, 0.15 + o.speed / (o.L * 0.5));
        omega = (0.2 * Math.sin(h.time * 0.11 + o.seed * 3) + 0.12 * Math.sin(h.time * 0.37 + o.seed * 7)) * lazy;
        const ahead = o.L * 0.9 + 0.03;
        if (!this.clear(o.x, o.z, o.heading, ahead)) {
          if (o.avoid === 0) o.avoid = this.clear(o.x, o.z, o.heading + 0.7, ahead) || !this.clear(o.x, o.z, o.heading - 0.7, ahead) ? 1 : -1;
          omega = 0.6 * o.avoid;
          speed *= 0.3;
        } else {
          o.avoid = 0;
          const away = this.crowd(o);
          if (away) omega = 0.45 * away;
        }
      }
      if (steerTo !== null) omega = clamp(wrapAngle(steerTo - o.heading) * 1.5, -turnRate, turnRate);
      o.turn = lerp(o.turn, omega, damp(3, dt));
      o.heading = wrapAngle(o.heading + o.turn * dt);

      // Moving, only where there is water deep enough and the rock is not
      // too steep to drape over.
      o.speed = lerp(o.speed, speed, damp(1.5, dt));
      const free = o.mode === 'swim' || o.mode === 'flee';
      const step = o.speed * dt;
      const nx = o.x + Math.cos(o.heading) * step;
      const nz = o.z + Math.sin(o.heading) * step;
      // A swim can end on a wall too steep to glide on; from there it may
      // still creep anywhere no steeper, so it works its way back down.
      const steepNow = !free && g.normal(o.x, o.z, 0.03)[1] <= 0.72;
      const slope = g.normal(nx, nz, 0.03)[1];
      const creep = (slope > 0.72 || (steepNow && slope >= g.normal(o.x, o.z, 0.03)[1])) && stepClear(h, o.x, o.z, nx, nz, 0.02);
      if (g.inPool(nx, nz, free ? 0.04 : MIN_DEPTH) && (free || creep)) {
        o.x = nx;
        o.z = nz;
      } else {
        o.speed *= 0.5;
      }

      // The body follows the path it has glided along, and sways in a surge.
      const bendMax = o.variety === 1 || o.variety === 2 ? 0.8 : 1.2;
      const bendWant = clamp((o.turn * o.L) / Math.max(o.speed, 0.006), -bendMax, bendMax) + o.sway * 0.25;
      o.bend = lerp(o.bend, bendWant, damp(2, dt));
      o.contract = lerp(o.contract, contract, damp(contract > o.contract ? 6 : 0.6, dt));
      o.rhino = lerp(o.rhino, rhino, damp(rhino < o.rhino ? 9 : 0.5, dt));
      o.gills = lerp(o.gills, gills, damp(gills < o.gills ? 9 : 0.45, dt));
      o.lift = lerp(o.lift, lift, damp(lift > o.lift ? 2.5 : 1.2, dt));
      o.swim = lerp(o.swim, swim, damp(2, dt));
      o.flap = lerp(o.flap, flap, damp(flap > o.flap ? 4 : 1, dt));
      o.look = lerp(o.look, look, damp(1.5, dt));
      o.cling = lerp(o.cling, cling, damp(cling > o.cling ? 5 : 0.8, dt));
      o.flare = Math.max(0, o.flare - dt * 0.35);
      o.sway = lerp(o.sway, senses.surge * Math.sin(h.time * 2.3 + o.seed) * o.cling, damp(4, dt));

      if (o.swim > 0.01) o.swimPhase += dt * Math.PI * 2 * 1.1;
      if (o.flap > 0.01) o.flapPhase += dt * Math.PI * 2 * 0.85;
      o.glide += dt * (0.6 + (25 * o.speed) / o.L);
      o.breathe += dt * 1.1;
      o.swingPhase += dt * (o.mode === 'glide' ? 0.8 : 0.4);
      const swingAmp = o.mode === 'retract' ? 0 : o.mode === 'curious' ? 0.08 : 0.22;
      o.swing = lerp(o.swing, swingAmp * Math.sin(o.swingPhase), damp(3, dt));

      if (o.puffs > 0) {
        o.puffTimer -= dt;
        if (o.puffTimer <= 0) {
          this.ink(o);
          o.puffs--;
          o.puffTimer = 0.22;
        }
      }

      const ground = g.height(o.x, o.z);
      o.y = lerp(o.y, ground, damp(6, dt));
      const n = g.normal(o.x, o.z, Math.max(o.L * 0.5, 0.03));
      const k = damp(3, dt);
      const up: Vec3 = [lerp(o.up[0], n[0], k), lerp(o.up[1], n[1], k), lerp(o.up[2], n[2], k)];
      const l = Math.hypot(...up) || 1;
      o.up = [up[0] / l, up[1] / l, up[2] / l];
    }
    this.pack();
  }

  /** Touched or harassed: the shawl swims, the sea hare inks and flees, the rest shrink. */
  private disturb(o: Slug, from: Point, touched: boolean) {
    const h = this.h;
    o.away = Math.atan2(o.z - from[1], o.x - from[0]);
    o.flare = 1;
    if (o.variety === 4) {
      if (h.time - o.inkedAt > 20) {
        o.inkedAt = h.time;
        o.puffs = 4;
        o.puffTimer = 0;
      }
      if (o.mode !== 'flee') {
        o.mode = 'flee';
        o.timer = 3 + h.random();
      }
      return;
    }
    if (o.variety === 0 && touched) {
      if (o.mode !== 'swim') {
        o.mode = 'swim';
        o.timer = 4 + h.random() * 2;
      }
      return;
    }
    if (o.mode === 'swim') return;
    o.timer = o.mode === 'retract' ? Math.max(o.timer, 3) : 3 + h.random() * 3;
    o.mode = 'retract';
  }

  /** A purple smoke screen, puffed from under the wings as it goes. */
  private ink(o: Slug) {
    const h = this.h;
    const first = o.puffs === 4;
    const size = o.L * (first ? 1 : 0.8);
    const back = o.heading + Math.PI + (h.random() - 0.5) * 0.9;
    const x = o.x - Math.cos(o.heading) * o.L * 0.15;
    const z = o.z - Math.sin(o.heading) * o.L * 0.15;
    h.ink.puff(x, Math.min(o.y + o.L * 0.15, -size * 0.4), z, Math.cos(back) * 0.05, Math.sin(back) * 0.05, size, first ? 1 : 0.8, 1);
  }

  /**
   * Water deep enough ahead, over rock gentle enough to glide on, and not
   * into an anemone or anything else fixed there (moving away is always fine).
   */
  private clear(x: number, z: number, angle: number, look: number) {
    const g = this.h.ground;
    const ax = x + Math.cos(angle) * look;
    const az = z + Math.sin(angle) * look;
    if (!g.inPool(ax, az, MIN_DEPTH) || g.normal(ax, az, 0.03)[1] <= 0.75) return false;
    for (const f of footprints(this.h)) {
      const after = Math.hypot(f.x - ax, f.z - az);
      if (after < f.r + 0.02 && after < Math.hypot(f.x - x, f.z - z)) return false;
    }
    return true;
  }

  /** Which way to turn to keep off another slug just ahead, or 0. */
  private crowd(o: Slug) {
    for (const q of this.all) {
      if (q === o) continue;
      const dx = q.x - o.x;
      const dz = q.z - o.z;
      if (Math.hypot(dx, dz) > (o.L + q.L) * 0.7 + 0.03) continue;
      const rel = wrapAngle(Math.atan2(dz, dx) - o.heading);
      if (Math.abs(rel) < 1.4) return rel > 0 ? -1 : 1;
    }
    return 0;
  }

  private pack() {
    const out = this.kind.data;
    this.all.forEach((o, i) => {
      out.set(
        [
          o.x, o.y, o.z, o.heading,
          ...o.up, o.L,
          o.variety, o.seed, o.bend, o.swing,
          o.contract, o.rhino, o.gills, o.lift,
          o.swim, o.flap, o.flapPhase, o.glide,
          o.lookAngle, o.look, o.sway, o.cling,
          o.flare, o.breathe, o.swimPhase, 0,
        ],
        i * FLOATS,
      );
    });
  }
}

export const slugs: SpeciesDef = {
  label: 'slugs',
  code: `const SLUG_GRID = vec2f(${MESH.terrain[0]}.0, ${MESH.terrain[1]}.0);\n${code}`,
  mesh,
  count: COUNTS.slugs,
  floats: FLOATS,
  make: (kind, habitat) => new Slugs(kind, habitat),
};
