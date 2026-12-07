// Ground taken by creatures that live fixed to the rock or creep slowly over
// it, so the next ones to settle (and the slow wanderers) keep clear.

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
