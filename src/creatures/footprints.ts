// Ground taken by creatures that live fixed to the rock or creep slowly over
// it, so the next ones to settle (and the slow wanderers) keep clear.

import { clamp } from '../math';
import type { Habitat } from './habitat';

export interface Footprint {
  x: number;
  z: number;
  /** Radius it covers on the rock. */
  r: number;
}

const prints = new WeakMap<Habitat, Footprint[]>();

/** Every footprint registered in this pool. */
export function footprints(h: Habitat): Footprint[] {
  let list = prints.get(h);
  if (!list) prints.set(h, (list = []));
  return list;
}

/** Is a circle of radius `r` at (x, z) clear of every footprint but `self`? */
export function clearOf(h: Habitat, x: number, z: number, r: number, self?: Footprint) {
  for (const f of footprints(h)) if (f !== self && Math.hypot(f.x - x, f.z - z) < f.r + r) return false;
  return true;
}

/**
 * May something of radius `r` step from (x0, z0) to (x1, z1)? Stepping off a
 * footprint is always fine, and so is stepping over one smaller than `over`.
 */
export function stepClear(h: Habitat, x0: number, z0: number, x1: number, z1: number, r: number, over = 0) {
  for (const f of footprints(h)) {
    if (f.r < over) continue;
    const after = Math.hypot(f.x - x1, f.z - z1);
    if (after < f.r + r && after < Math.hypot(f.x - x0, f.z - z0)) return false;
  }
  return true;
}

/**
 * Does the straight way from (x0, z0) to (x1, z1) pass clear of every
 * footprint? Starting on one, the way only has to lead off it.
 */
export function pathClear(h: Habitat, x0: number, z0: number, x1: number, z1: number, r: number) {
  const dx = x1 - x0;
  const dz = z1 - z0;
  const len2 = dx * dx + dz * dz || 1e-9;
  for (const f of footprints(h)) {
    const reach = f.r + r;
    const t = ((f.x - x0) * dx + (f.z - z0) * dz) / len2;
    if (Math.hypot(f.x - x0, f.z - z0) < reach) {
      if (t > 0) return false;
      continue;
    }
    const along = clamp(t, 0, 1);
    if (Math.hypot(x0 + dx * along - f.x, z0 + dz * along - f.z) < reach) return false;
  }
  return true;
}

/**
 * If a circle of radius `r` at (x, z) sits on a footprint, the nearest point
 * just off it that `ok` accepts and no other footprint covers; otherwise null.
 */
export function exitPoint(h: Habitat, x: number, z: number, r: number, ok: (x: number, z: number) => boolean = () => true): [number, number] | null {
  for (const f of footprints(h)) {
    const d = Math.hypot(x - f.x, z - f.z);
    if (d >= f.r + r) continue;
    const a0 = d > 1e-4 ? Math.atan2(z - f.z, x - f.x) : 0;
    const out = f.r + r + 0.02;
    for (let k = 0; k < 9; k++) {
      const a = a0 + (k % 2 ? 1 : -1) * Math.ceil(k / 2) * 0.6;
      const px = f.x + Math.cos(a) * out;
      const pz = f.z + Math.sin(a) * out;
      if (ok(px, pz) && clearOf(h, px, pz, r)) return [px, pz];
    }
    return null;
  }
  return null;
}

/**
 * Where something of radius `r` stepping from (x0, z0) toward (x1, z1) ends
 * up. A step that would enter a footprint slides round its edge instead, at
 * the same pace, the way a crab skirts an anemone rather than stopping dead.
 * Where the edge is blocked both ways it stays put, and it never slides
 * straight back along `prev` (its last step), which would only rock it to and
 * fro where two footprints meet.
 */
export function slide(h: Habitat, x0: number, z0: number, x1: number, z1: number, r: number, over = 0, prev?: readonly [number, number]): [number, number] {
  if (stepClear(h, x0, z0, x1, z1, r, over)) return [x1, z1];
  const dx = x1 - x0;
  const dz = z1 - z0;
  const len = Math.hypot(dx, dz);
  const back = prev ? -0.2 * len * Math.hypot(prev[0], prev[1]) : 0;
  for (const f of footprints(h)) {
    if (f.r < over) continue;
    const after = Math.hypot(f.x - x1, f.z - z1);
    const before = Math.hypot(f.x - x0, f.z - z0);
    if (after >= f.r + r || after >= before || before < 1e-6) continue;
    // Along the edge, on whichever side the step was already leaning, or else the other.
    const ox = (x0 - f.x) / before;
    const oz = (z0 - f.z) / before;
    const lean = dz * ox - dx * oz >= 0 ? 1 : -1;
    for (const side of [lean, -lean]) {
      const tx = x0 - oz * side * len;
      const tz = z0 + ox * side * len;
      if (prev && (tx - x0) * prev[0] + (tz - z0) * prev[1] < back) continue;
      if (stepClear(h, x0, z0, tx, tz, r, over)) return [tx, tz];
    }
    break;
  }
  return [x0, z0];
}
