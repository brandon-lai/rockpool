// Prawns: the rock-pool prawn Palaemon elegans, clear as glass, and the red
// rock shrimp Lysmata californica, a cleaner. They walk the rock by the
// shelters, picking at it with their tiny claws, antennae sweeping, and now
// and then swim a little way on beating swimmerets. A touch, a fast hand or
// the octopus and they tail-flip: the abdomen snaps under and they shoot
// backwards, once or twice, then freeze. Hold a hand still over the water
// and a cleaner swims up to it, rocks from side to side, and picks at it; a
// rock-pool prawn creeps closer, warily. They cling when the surge comes,
// keep by their shelters by day and come out into the open at night.

import { COUNTS } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, smoothstep, wrapAngle } from '../math';
import prawnCode from '../shaders/prawn.wgsl?raw';
import { clearOf, exitPoint, stepClear } from './footprints';
import type { Habitat, Point, Senses, Species } from './habitat';
import type { SpeciesDef } from './registry';

type Mode = 'rest' | 'walk' | 'pick' | 'swim' | 'flip' | 'freeze' | 'approach' | 'dance' | 'groom' | 'peer';

interface Prawn {
  /** 0 the rock-pool prawn, 1 the cleaner. */
  variety: number;
  length: number;
  seed: number;
  home: Point;
  x: number;
  z: number;
  /** Height above the rock: 0 standing on it. */
  alt: number;
  heading: number;
  mode: Mode;
  timer: number;
  target: Point;
  /** How high above the rock it swims on the way. */
  cruise: number;
  pace: number;
  up: [number, number, number];
  // Its pose, as the shader reads it.
  flex: number;
  swim: number;
  gait: number;
  pickPhase: number;
  pick: number;
  sweep: number;
  sweepTo: number;
  sweepIn: number;
  rock: number;
  lift: number;
  fan: number;
  pleo: number;
  cling: number;
  pitch: number;
  reachUp: number;
  stride: number;
  /** A tail flip: from where to where, and the heading it whips round to. */
  flipFrom: Point;
  flipTo: Point;
  flipAlt: number;
  flipT: number;
  flips: number;
  flipHeading: number;
  flipStart: number;
  sinceFlip: number;
  /** Seconds since it began answering a hand, and until its next pick at it. */
  visit: number;
  dropIn: number;
}

const FLOATS = 24;
/** The least water they walk in. */
const DEPTH = 0.05;
const FLIP_TIME = 0.15;
/** Where a cleaner hangs under a still hand: its claws reach just under the surface. */
const HOVER_Y = -0.045;
const HAND_DEPTH = 0.06;

/** Carapace and abdomen, rostrum, tail fan, legs, antennae, antennules, eyes, antennal scales, swimmerets. */
function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 26, 8, true);
  gridPart(v, i, 1, 16, 1);
  gridPart(v, i, 2, 4, 10);
  for (let k = 0; k < 10; k++) gridPart(v, i, 3 + k, 4, 3, true);
  for (let k = 0; k < 2; k++) gridPart(v, i, 13 + k, 12, 3, true);
  for (let k = 0; k < 4; k++) gridPart(v, i, 15 + k, 3, 3, true);
  for (let k = 0; k < 2; k++) gridPart(v, i, 19 + k, 3, 8, true);
  for (let k = 0; k < 2; k++) gridPart(v, i, 21 + k, 2, 1);
  for (let k = 0; k < 5; k++) gridPart(v, i, 23 + k, 1, 2);
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

const answering = (q: Prawn) => q.mode === 'approach' || q.mode === 'dance' || q.mode === 'groom';
const calm = (q: Prawn) => q.mode !== 'flip' && q.mode !== 'freeze' && q.sinceFlip > 4;

class Prawns implements Species {
  private all: Prawn[] = [];

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const g = h.ground;
    // Shelters out from under the anemones, unless there are none.
    const open = h.shelters.filter((s) => clearOf(h, s[0], s[1], 0.04));
    const shelters = open.length ? open : h.shelters.length ? h.shelters : [h.poolPoint(0.1) ?? [0, 0.4]];
    const first = Math.floor(h.random() * shelters.length);
    let pair: Point | null = null;
    for (let k = 0; k < kind.capacity; k++) {
      // Cleaners live in pairs: the second of each pair shares the first's shelter.
      const variety = k % 5 === 1 || k % 5 === 3 ? 1 : 0;
      let home = shelters[(first + k * 5) % shelters.length];
      if (variety === 1) {
        if (pair) {
          home = pair;
          pair = null;
        } else {
          pair = home;
        }
      }
      let x = home[0];
      let z = home[1];
      for (let t = 0; t < 30; t++) {
        const a = h.random() * Math.PI * 2;
        const r = 0.03 + h.random() * 0.1;
        const px = home[0] + Math.cos(a) * r;
        const pz = home[1] + Math.sin(a) * r;
        if (g.inPool(px, pz, DEPTH) && g.normal(px, pz, 0.015)[1] > 0.6) {
          x = px;
          z = pz;
          break;
        }
      }
      this.all.push({
        variety,
        length: variety === 1 ? lerp(0.075, 0.09, h.random()) : lerp(0.07, 0.085, h.random()),
        seed: h.random() * 50,
        home,
        x,
        z,
        alt: 0,
        heading: h.random() * Math.PI * 2,
        mode: 'rest',
        timer: h.random() * 3,
        target: [x, z],
        cruise: 0,
        pace: 0.03,
        up: g.normal(x, z, 0.015),
        flex: 0,
        swim: 0,
        gait: h.random() * 6,
        pickPhase: h.random() * 6,
        pick: 0,
        sweep: 0,
        sweepTo: 0,
        sweepIn: 0,
        rock: 0,
        lift: 0.13,
        fan: 0.15,
        pleo: 0,
        cling: 0,
        pitch: 0,
        reachUp: 0,
        stride: 0,
        flipFrom: [x, z],
        flipTo: [x, z],
        flipAlt: 0,
        flipT: 0,
        flips: 0,
        flipHeading: 0,
        flipStart: 0,
        sinceFlip: 10,
        visit: 0,
        dropIn: 0,
      });
    }
  }

  get curious() {
    return this.all.some((q) => answering(q) || q.mode === 'peer');
  }

  touch(at: Point, strength: number) {
    for (const q of this.all) {
      if (q.mode === 'flip') continue;
      if (Math.hypot(q.x - at[0], q.z - at[1]) < 0.35 * Math.max(strength, 0.7)) this.flip(q, at);
    }
  }

  onSurge() {
    for (const q of this.all) {
      if (q.mode === 'swim') this.settle(q, 1.5);
    }
  }

  update(dt: number, senses: Senses) {
    const h = this.h;
    const g = h.ground;
    const p = senses.pointer;
    const night = senses.night;
    const hand = !!p && g.height(p[0], p[1]) < -HAND_DEPTH;
    const still = hand && senses.stillFor > 2;
    const surge = smoothstep(0.1, 0.4, senses.surge);

    // A still hand: the nearest calm cleaner within reach comes to clean it
    // (whichever already is keeps at it), and the nearest rock-pool prawn
    // creeps up to look. Neither comes while the octopus is at it.
    let cleaner: Prawn | null = null;
    let peeker: Prawn | null = null;
    if (still && p && !h.hunterNear(p[0], p[1], 0.1)) {
      cleaner = this.all.find(answering) ?? null;
      peeker = this.all.find((q) => q.mode === 'peer') ?? null;
      let bestC = 0.6;
      let bestP = 0.6;
      let nearC: Prawn | null = null;
      let nearP: Prawn | null = null;
      for (const q of this.all) {
        if (!calm(q)) continue;
        const d = Math.hypot(q.x - p[0], q.z - p[1]);
        if (q.variety === 1 && d < bestC) {
          bestC = d;
          nearC = q;
        } else if (q.variety === 0 && d < bestP) {
          bestP = d;
          nearP = q;
        }
      }
      cleaner ??= nearC;
      peeker ??= nearP;
    }

    for (const q of this.all) {
      q.sinceFlip += dt;
      const L = q.length;

      // Danger first: a fast hand close by, or the octopus on the prowl.
      if (q.mode !== 'flip' && q.sinceFlip > 0.5) {
        const hunter = h.hunterNear(q.x, q.z, 0.1);
        if (p && senses.speed > 0.6 && Math.hypot(q.x - p[0], q.z - p[1]) < 0.35) this.flip(q, p);
        else if (hunter) this.flip(q, [hunter.x, hunter.z]);
      }

      // Fleeing, or frozen with fright after, it answers no hand.
      const shaken = q.mode === 'flip' || q.mode === 'freeze';
      if (q === cleaner && !answering(q) && !shaken) {
        q.mode = 'approach';
        q.visit = 0;
        q.timer = 20;
      } else if (q !== cleaner && answering(q)) {
        // The hand moved or went: back down home.
        this.swimTo(q, this.spot(q, night), 0.03);
      }
      if (q === peeker && q.mode !== 'peer' && !shaken) {
        q.mode = 'peer';
        q.timer = 0.4;
        q.dropIn = 0.8;
      } else if (q !== peeker && q.mode === 'peer') {
        // Spooked when the hand moves: a quick walk back home.
        q.mode = 'walk';
        q.target = this.spot(q, night);
        q.pace = 0.07;
        q.timer = 4;
      }

      let speed = 0;
      let rise = 0;
      let wantAlt = 0;
      let lift = 0.135;
      let pitch = 0;
      let pick = 0;
      let swim = 0;
      let fan = 0.15;
      let reachUp = 0;
      let rock = 0;
      let face: number | null = null;
      let turnRate = 3;
      let pleoRate = 0.7;
      let pickRate = 3.2;
      let sweepAmp = 0.8;
      let sweepAt: number | null = null;

      switch (q.mode) {
        case 'rest':
          q.timer -= dt;
          lift = 0.125;
          if (this.walkOff(q)) break;
          if (q.timer <= 0) this.next(q, night);
          break;
        case 'pick':
          q.timer -= dt;
          if (this.walkOff(q)) break;
          pick = 1;
          lift = 0.12;
          pitch = -0.06;
          if (q.timer <= 0) this.next(q, night);
          break;
        case 'walk': {
          const d = Math.hypot(q.target[0] - q.x, q.target[1] - q.z);
          face = Math.atan2(q.target[1] - q.z, q.target[0] - q.x);
          speed = q.pace * Math.min(1, d / 0.02 + 0.3);
          sweepAmp = 1;
          q.timer -= dt;
          if (d < 0.008 || q.timer <= 0) this.next(q, night);
          break;
        }
        case 'swim': {
          const d = Math.hypot(q.target[0] - q.x, q.target[1] - q.z);
          face = Math.atan2(q.target[1] - q.z, q.target[0] - q.x);
          speed = q.pace * Math.min(1, d / 0.04 + 0.25);
          wantAlt = Math.min(q.cruise, d * 0.5);
          rise = 0.1;
          swim = 1;
          fan = 0.55;
          pleoRate = 7;
          turnRate = 4;
          q.timer -= dt;
          if ((d < 0.012 && q.alt < 0.01) || q.timer <= 0) this.settle(q, lerp(1, 3, h.random()));
          break;
        }
        case 'flip':
          this.flipStep(q, dt);
          swim = 1;
          fan = 1;
          sweepAmp = 0;
          break;
        case 'freeze':
          q.timer -= dt;
          lift = 0.1;
          sweepAmp = 0;
          pleoRate = 0;
          if (q.timer <= 0) {
            q.mode = 'rest';
            q.timer = 1 + h.random() * 2;
          }
          break;
        case 'approach':
        case 'dance':
        case 'groom': {
          // Up under the hand, head first, the claws just reaching it.
          const hx = p ? p[0] : q.x;
          const hz = p ? p[1] : q.z;
          const dx = hx - q.x;
          const dz = hz - q.z;
          const d = Math.hypot(dx, dz);
          const ground = g.height(q.x, q.z);
          wantAlt = Math.max(HOVER_Y - ground, 0);
          rise = 0.09;
          swim = 1;
          fan = 0.45;
          pleoRate = 5;
          turnRate = 4;
          q.visit += dt;
          if (q.mode === 'approach') {
            // Swims across low, rising as it nears.
            const reach = L * 0.09;
            face = d > 0.02 ? Math.atan2(dz, dx) : null;
            speed = 0.12 * clamp((d - reach) / 0.05, 0, 1);
            wantAlt *= clamp(1.4 - d / 0.3, 0.15, 1);
            sweepAmp = 1;
            if (d < reach + 0.012 && Math.abs(q.alt - (HOVER_Y - ground)) < 0.01) {
              q.mode = 'dance';
              q.timer = 1.8;
            }
            q.timer -= dt;
            if (q.timer <= 0) this.swimTo(q, this.spot(q, night), 0.03);
          } else {
            // Holds station under it.
            const reach = L * 0.09;
            const ex = q.x + Math.cos(q.heading) * reach;
            const ez = q.z + Math.sin(q.heading) * reach;
            q.x += (hx - ex) * damp(3, dt);
            q.z += (hz - ez) * damp(3, dt);
            pleoRate = 3;
            if (q.mode === 'dance') {
              // The cleaner's dance: rocking from side to side, antennae waving.
              rock = Math.sin(q.visit * Math.PI * 2 * 1.6);
              sweepAt = Math.sin(q.visit * Math.PI * 2 * 1.1) * 0.9;
              q.timer -= dt;
              if (q.timer <= 0) {
                q.mode = 'groom';
                q.dropIn = 0.2;
              }
            } else {
              rock = Math.sin(q.visit * Math.PI * 2 * 0.8) * 0.2;
              pitch = 0.75;
              reachUp = 1;
              pick = 1;
              pickRate = 4.5;
              sweepAt = Math.sin(q.visit * 2.3) * 0.5;
              q.dropIn -= dt;
              if (q.dropIn <= 0) {
                q.dropIn = 0.3 + h.random() * 0.2;
                const j = 0.006;
                h.drops.push([hx + (h.random() - 0.5) * 2 * j, hz + (h.random() - 0.5) * 2 * j, 0.006, 0.0003]);
              }
            }
          }
          break;
        }
        case 'peer': {
          // Creeps toward the hand in fits and starts, then stands tall
          // a little way off, antennae reaching for it.
          if (!p) break;
          const dx = p[0] - q.x;
          const dz = p[1] - q.z;
          const d = Math.hypot(dx, dz);
          const toHand = Math.atan2(dz, dx);
          face = toHand;
          sweepAt = clamp(wrapAngle(toHand - q.heading) / 0.6, -1, 1) * 0.5 + Math.sin(h.time * 3 + q.seed) * 0.25;
          lift = 0.16;
          pitch = 0.18;
          // A burst while the timer runs, then a pause (its length kept in dropIn).
          q.timer -= dt;
          if (d > 0.16 && q.timer > 0) speed = 0.05;
          if (q.timer < -q.dropIn) {
            q.timer = lerp(0.25, 0.5, h.random());
            q.dropIn = lerp(0.5, 1.3, h.random());
          }
          break;
        }
      }

      // The surge: hold on, low and wide, and stop.
      q.cling = lerp(q.cling, surge, damp(4, dt));
      if (q.cling > 0.4 && (q.mode === 'walk' || q.mode === 'pick' || q.mode === 'swim' || q.mode === 'peer')) this.settle(q, 1 + h.random());
      if (q.cling > 0.4 && q.mode === 'rest') speed = 0;

      // Turn, then move.
      const before = q.heading;
      if (face !== null) {
        const off = wrapAngle(face - q.heading);
        q.heading = wrapAngle(q.heading + clamp(off, -turnRate * dt, turnRate * dt));
        speed *= clamp(1 - Math.abs(off) / 1.4, 0, 1);
      }
      const turning = Math.abs(wrapAngle(q.heading - before)) / Math.max(dt, 1e-4);
      if (q.mode !== 'flip' && speed > 0) {
        const nx = q.x + Math.cos(q.heading) * speed * dt;
        const nz = q.z + Math.sin(q.heading) * speed * dt;
        const onFoot = swim <= 0.5;
        if (g.inPool(nx, nz, onFoot ? DEPTH : 0.03) && (!onFoot || (g.normal(nx, nz, 0.015)[1] > 0.55 && stepClear(h, q.x, q.z, nx, nz, 0.02)))) {
          q.x = nx;
          q.z = nz;
        } else if (q.mode === 'walk' || q.mode === 'swim') {
          q.timer = Math.min(q.timer, 0);
        }
      }
      if (q.mode !== 'flip') {
        // Rise and sink toward the height it wants, faster to land.
        const step = (wantAlt > q.alt ? Math.max(rise, 0.03) : Math.max(rise, 0.06)) * dt;
        q.alt = Math.max(0, q.alt + clamp(wantAlt - q.alt, -step, step));
        if (swim > 0.5) pitch += clamp((wantAlt - q.alt) * 6, -0.35, 0.35);
      }

      // Keep apart from each other on the rock.
      for (const o of this.all) {
        if (o === q || o.mode === 'flip' || q.mode === 'flip') continue;
        const dx = q.x - o.x;
        const dz = q.z - o.z;
        const d = Math.hypot(dx, dz);
        if (d > 1e-4 && d < 0.05 && Math.abs(q.alt - o.alt) < 0.03) {
          const push = (0.05 - d) * damp(4, dt);
          const nx = q.x + (dx / d) * push;
          const nz = q.z + (dz / d) * push;
          if (g.inPool(nx, nz, 0.03)) {
            q.x = nx;
            q.z = nz;
          }
        }
      }

      // The ground's slope, levelling off as it swims up.
      const n = g.normal(q.x, q.z, 0.015);
      const level = clamp(q.alt / 0.02, 0, 1) * 0.9;
      const ux = lerp(n[0], 0, level);
      const uy = lerp(n[1], 1, level);
      const uz = lerp(n[2], 0, level);
      const ul = Math.hypot(ux, uy, uz);
      const k = damp(8, dt);
      q.up = [lerp(q.up[0], ux / ul, k), lerp(q.up[1], uy / ul, k), lerp(q.up[2], uz / ul, k)];

      // Pose.
      const stride = clamp(Math.abs(speed) / 0.03 + turning * 0.4, 0, 1) * (1 - swim);
      q.stride = lerp(q.stride, stride, damp(8, dt));
      q.gait += (Math.abs(speed) / (0.12 * L) + turning * 0.5) * Math.PI * 2 * dt * (1 - swim);
      q.pickPhase += pickRate * Math.PI * 2 * dt;
      q.pick = lerp(q.pick, pick, damp(6, dt));
      q.swim = lerp(q.swim, swim, damp(q.mode === 'flip' ? 40 : 5, dt));
      q.fan = lerp(q.fan, fan, damp(q.mode === 'flip' ? 40 : 4, dt));
      q.pleo += pleoRate * Math.PI * 2 * dt;
      q.lift = lerp(q.lift, lift * (1 - 0.35 * q.cling), damp(5, dt));
      q.pitch = lerp(q.pitch, pitch, damp(4, dt));
      q.reachUp = lerp(q.reachUp, reachUp, damp(4, dt));
      q.rock = lerp(q.rock, rock, damp(10, dt));
      if (q.mode !== 'flip') q.flex = lerp(q.flex, 0, damp(10, dt));

      // Antennae: sweeping now one way, now the other; held still when frozen.
      q.sweepIn -= dt;
      if (q.sweepIn <= 0) {
        q.sweepTo = (h.random() * 2 - 1) * sweepAmp;
        q.sweepIn = lerp(0.4, 1.8, h.random()) * (q.mode === 'walk' ? 0.6 : 1);
      }
      const sweepGoal = sweepAt ?? q.sweepTo * (sweepAmp > 0 ? 1 : 0);
      if (sweepAmp > 0 || sweepAt !== null) q.sweep = lerp(q.sweep, sweepGoal, damp(sweepAt !== null ? 8 : 3, dt));
    }
    this.pack();
  }

  /** What to do next: rest, pick, walk somewhere, or a short swim. More about, and more swimming, at night. */
  private next(q: Prawn, night: number) {
    const h = this.h;
    const r = h.random();
    if (r < lerp(0.06, 0.28, night)) {
      this.swimTo(q, this.spot(q, night), lerp(0.015, 0.04, h.random()));
    } else if (r < 0.42) {
      q.mode = 'pick';
      q.timer = lerp(2, 6, h.random());
    } else if (r < lerp(0.62, 0.8, night)) {
      q.mode = 'walk';
      q.target = this.spot(q, night);
      q.pace = lerp(0.022, 0.04, h.random()) * lerp(0.85, 1.2, night);
      q.timer = 8;
    } else {
      q.mode = 'rest';
      q.timer = lerp(3, 8, h.random()) * lerp(1, 0.35, night);
    }
  }

  /** Landed on an anemone or another fixed creature (an escape flip ends anywhere): walk off it. */
  private walkOff(q: Prawn) {
    const g = this.h.ground;
    const out = exitPoint(this.h, q.x, q.z, 0.02, (x, z) => g.inPool(x, z, DEPTH) && g.normal(x, z, 0.015)[1] > 0.55);
    if (!out) return false;
    q.mode = 'walk';
    q.target = out;
    q.pace = 0.035;
    q.timer = 6;
    return true;
  }

  private swimTo(q: Prawn, to: Point, cruise: number) {
    q.mode = 'swim';
    q.target = to;
    q.cruise = cruise;
    q.pace = lerp(0.1, 0.14, this.h.random());
    q.timer = 6;
  }

  /** Down onto the rock and still for a moment. */
  private settle(q: Prawn, rest: number) {
    q.mode = 'rest';
    q.timer = rest;
  }

  /**
   * Somewhere to go: by day close by its shelter, in under the walls; by
   * night further out, in the open. Never toward a hunter.
   */
  private spot(q: Prawn, night: number): Point {
    const h = this.h;
    const g = h.ground;
    const range = lerp(0.14, 0.5, night);
    let best: Point = q.home;
    let bestScore = -Infinity;
    for (let t = 0; t < 12; t++) {
      const a = h.random() * Math.PI * 2;
      const r = Math.sqrt(h.random()) * range;
      const x = q.home[0] + Math.cos(a) * r;
      const z = q.home[1] + Math.sin(a) * r;
      if (!g.inPool(x, z, DEPTH) || g.normal(x, z, 0.015)[1] < 0.6 || !clearOf(h, x, z, 0.03)) continue;
      const walls = h.walls(x, z, 0.12, 0.05);
      const far = Math.hypot(x - q.x, z - q.z);
      const score = walls * 0.25 * (1 - night) - far * lerp(3, 0.5, night) + h.random() * 0.4 - (h.hunterNear(x, z, 0.2) ? 5 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = [x, z];
      }
    }
    return best;
  }

  /**
   * The caridoid escape: the abdomen snaps under and the prawn shoots
   * backwards, away from the threat, through open water.
   */
  private flip(q: Prawn, from: Point) {
    const h = this.h;
    const away = Math.atan2(q.z - from[1], q.x - from[0]);
    const want = lerp(0.2, 0.3, h.random());
    let bestA = away;
    let bestRun = -1;
    for (const off of [0, 0.45, -0.45, 0.9, -0.9, 1.4, -1.4, 2, -2]) {
      const run = h.clearRun(q.x, q.z, away + off, want, 0.03);
      if (run > bestRun + 0.03) {
        bestRun = run;
        bestA = away + off;
      }
      if (run >= want - 0.04) break;
    }
    q.flips = h.random() < 0.5 ? 2 : 1;
    this.launch(q, bestA, Math.max(Math.min(want, bestRun), 0.03));
  }

  private launch(q: Prawn, angle: number, dist: number) {
    q.mode = 'flip';
    q.flipT = 0;
    q.flipFrom = [q.x, q.z];
    q.flipTo = [q.x + Math.cos(angle) * dist, q.z + Math.sin(angle) * dist];
    q.flipAlt = q.alt;
    // Tail first: it ends facing back the way it came.
    q.flipStart = q.heading;
    q.flipHeading = angle + Math.PI;
    q.sinceFlip = 0;
    q.pick = 0;
    q.reachUp = 0;
    q.rock = 0;
  }

  private flipStep(q: Prawn, dt: number) {
    q.flipT += dt;
    const s = clamp(q.flipT / FLIP_TIME, 0, 1);
    if (q.flipT < 0) return;
    const e = 1 - (1 - s) ** 3;
    q.x = lerp(q.flipFrom[0], q.flipTo[0], e);
    q.z = lerp(q.flipFrom[1], q.flipTo[1], e);
    q.alt = q.flipAlt * (1 - e) + Math.sin(Math.PI * Math.min(s * 1.4, 1)) * 0.035 + 0.012 * e;
    q.heading = wrapAngle(q.flipStart + wrapAngle(q.flipHeading - q.flipStart) * smoothstep(0, 0.6, s));
    // Snapped under in the first third, straightening by the end.
    q.flex = s < 0.3 ? smoothstep(0, 0.3, s) : 1 - smoothstep(0.3, 1, s);
    if (s < 1) return;
    q.flips--;
    if (q.flips > 0) {
      const back = q.heading + Math.PI;
      const run = this.h.clearRun(q.x, q.z, back, 0.18, 0.03);
      if (run >= 0.08) {
        this.launch(q, back, run * 0.75);
        q.flipT = -0.07;
        return;
      }
    }
    q.mode = 'freeze';
    q.timer = lerp(1.5, 3, this.h.random());
    q.flex = 0;
  }

  private pack() {
    const out = this.kind.data;
    const g = this.h.ground;
    this.all.forEach((q, i) => {
      out.set(
        [
          q.x, g.height(q.x, q.z) + q.alt, q.z, q.heading,
          q.up[0], q.up[1], q.up[2], q.length,
          q.seed, q.variety, q.flex, q.swim,
          q.gait, q.pickPhase, q.pick, q.sweep,
          q.rock, q.lift, q.fan, q.pleo,
          q.cling, q.pitch, q.reachUp, q.stride,
        ],
        i * FLOATS,
      );
    });
  }
}

export const prawn: SpeciesDef = {
  label: 'prawns',
  code: prawnCode,
  mesh,
  count: COUNTS.prawns,
  floats: FLOATS,
  make: (kind, habitat) => new Prawns(kind, habitat),
};
