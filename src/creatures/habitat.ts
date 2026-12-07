// What every creature shares: the rock, the shelters in it, the ripples and
// ink they make, and where the hunters are this frame.

import type { Ground } from '../ground';
import type { Kind } from '../kind';
import { lerp } from '../math';
import type { Ink } from './ink';

export type Point = [number, number];
export type Drop = [number, number, number, number];

export interface Senses {
  pointer: Point | null;
  speed: number;
  stillFor: number;
  surge: number;
  night: number;
}

/** One species: its creatures, their GPU kind, and how they react. */
export interface Species {
  readonly kind: Kind;
  /** Steps every creature and writes the instance data. */
  update(dt: number, senses: Senses): void;
  touch(at: Point, strength: number): void;
  onSurge(size: number): void;
  /** True while one of them is answering a still hand. */
  readonly curious?: boolean;
}

/** Where the swell comes in from the sea. */
export const MOUTH: Point = [1.05, -0.55];

export class Habitat {
  readonly shelters: Point[] = [];
  readonly drops: Drop[] = [];
  /** Hunters this frame (an octopus prowling); small prey keep clear. */
  readonly hunters: { x: number; z: number; reach: number }[] = [];
  time = 0;
  surge = 0;
  night = 0;

  constructor(
    readonly ground: Ground,
    readonly random: () => number,
    readonly ink: Ink,
  ) {
    this.findShelters();
  }

  /** A random point in the pool between these depths. */
  poolPoint(minDepth: number, maxDepth = 1, tries = 400): Point | null {
    for (let t = 0; t < tries; t++) {
      const x = lerp(-2.4, 2.4, this.random());
      const z = lerp(-1.0, 1.75, this.random());
      const h = this.ground.height(x, z);
      if (this.ground.inPool(x, z, minDepth) && -h <= maxDepth) return [x, z];
    }
    return null;
  }

  /** A random point on the rock with its height in [low, high]. */
  rockPoint(low: number, high: number, tries = 600, accept?: (x: number, z: number) => boolean): Point | null {
    for (let t = 0; t < tries; t++) {
      const x = lerp(-2.4, 2.4, this.random());
      const z = lerp(-1.0, 1.75, this.random());
      const h = this.ground.height(x, z);
      if (h >= low && h <= high && (!accept || accept(x, z))) return [x, z];
    }
    return null;
  }

  /** Is there water of at least this depth within reach? */
  near(x: number, z: number, below: number, reach = 0.12) {
    for (let a = 0; a < 8; a++) {
      const ang = (a / 8) * Math.PI * 2;
      if (this.ground.height(x + Math.cos(ang) * reach, z + Math.sin(ang) * reach) < below) return true;
    }
    return false;
  }

  /** How many of eight directions rise into a wall within `reach`. */
  walls(x: number, z: number, reach = 0.22, rise = 0.1) {
    const h = this.ground.height(x, z);
    let n = 0;
    for (let a = 0; a < 8; a++) {
      const ang = (a / 8) * Math.PI * 2;
      if (this.ground.height(x + Math.cos(ang) * reach, z + Math.sin(ang) * reach) > h + rise) n++;
    }
    return n;
  }

  /** The nearest shelter that isn't toward the threat. */
  refuge(x: number, z: number, from: Point): Point | null {
    let best: Point | null = null;
    let score = Infinity;
    for (const s of this.shelters) {
      const toS = Math.hypot(s[0] - x, s[1] - z);
      const fromThreat = Math.hypot(s[0] - from[0], s[1] - from[1]);
      const sc = toS - fromThreat * 0.8;
      if (fromThreat > 0.45 && sc < score) {
        score = sc;
        best = s;
      }
    }
    return best;
  }

  /** How far one can go toward `angle` through water at least `depth` deep, up to `max`. */
  clearRun(x: number, z: number, angle: number, max: number, depth: number) {
    const c = Math.cos(angle);
    const s = Math.sin(angle);
    let d = 0;
    while (d + 0.04 <= max && this.ground.inPool(x + c * (d + 0.04), z + s * (d + 0.04), depth)) d += 0.04;
    return d;
  }

  /**
   * Where to flee from a threat: the best shelter at least `min` away with
   * open water all the way to it, or else the most open way away. Only places
   * `ok` accepts (say, not an urchin's crevice).
   */
  escape(x: number, z: number, from: Point, depth: number, min = 0.4, max = 0.9, ok?: (x: number, z: number) => boolean): Point {
    let best: Point | null = null;
    let score = Infinity;
    for (const s of this.shelters) {
      const toS = Math.hypot(s[0] - x, s[1] - z);
      const fromThreat = Math.hypot(s[0] - from[0], s[1] - from[1]);
      if (fromThreat < 0.45 || toS < min || toS > max * 1.6 || (ok && !ok(s[0], s[1]))) continue;
      const sc = toS - fromThreat * 0.8;
      if (sc < score && this.clearRun(x, z, Math.atan2(s[1] - z, s[0] - x), toS, depth) >= toS - 0.05) {
        score = sc;
        best = s;
      }
    }
    if (best) return best;
    const away = Math.atan2(z - from[1], x - from[0]);
    let bestA = away;
    let bestRun = 0;
    let bestScore = -Infinity;
    for (let k = 0; k < 16; k++) {
      const a = away + ((k < 8 ? k : 8 - k) / 16) * Math.PI * 2;
      const run = this.clearRun(x, z, a, max, depth);
      if (ok && !ok(x + Math.cos(a) * run, z + Math.sin(a) * run)) continue;
      const sc = run * (1.2 + Math.cos(a - away));
      if (sc > bestScore) {
        bestScore = sc;
        bestA = a;
        bestRun = run;
      }
    }
    return [x + Math.cos(bestA) * bestRun, z + Math.sin(bestA) * bestRun];
  }

  /**
   * The heading nearest `angle` whose point `look` ahead lies in water at
   * least `depth` deep, so a swimmer slides along a wall instead of stalling
   * against it. Returns `angle` itself when every way is shut.
   */
  clearWay(x: number, z: number, angle: number, look: number, depth: number) {
    for (const off of [0, 0.35, -0.35, 0.7, -0.7, 1.1, -1.1, 1.6, -1.6]) {
      const a = angle + off;
      if (this.ground.inPool(x + Math.cos(a) * look, z + Math.sin(a) * look, depth)) return a;
    }
    return angle;
  }

  /** The closest hunter whose reach this point is inside, if any. */
  hunterNear(x: number, z: number, margin = 0): { x: number; z: number; reach: number } | null {
    for (const h of this.hunters) {
      if (Math.hypot(h.x - x, h.z - z) < h.reach + margin) return h;
    }
    return null;
  }

  private findShelters() {
    for (let t = 0; t < 3000 && this.shelters.length < 18; t++) {
      const p = this.poolPoint(0.14, 1, 1);
      if (!p) continue;
      if (this.walls(...p) >= 2 && this.shelters.every((s) => Math.hypot(s[0] - p[0], s[1] - p[1]) > 0.35)) this.shelters.push(p);
    }
    if (this.shelters.length < 4) {
      for (let k = 0; k < 6; k++) {
        const p = this.poolPoint(0.12);
        if (p) this.shelters.push(p);
      }
    }
  }
}
