// Ink: soft clouds an octopus or a sea hare leaves behind. Each release is a
// few puffs that billow out, drift and thin away. The water pass darkens what
// it sees through them (water.wgsl).

import { lerp } from '../math';

export const MAX_PUFFS = 16;
/** A header vec4 (count), then two vec4s per puff. */
export const INK_FLOATS = 4 + MAX_PUFFS * 8;

/** 0 is an octopus's sepia, 1 a sea hare's purple. */
export type InkTint = 0 | 1;

interface Puff {
  x: number;
  y: number;
  z: number;
  vx: number;
  vy: number;
  vz: number;
  r0: number;
  r: number;
  spread: number;
  amount: number;
  tau: number;
  age: number;
  life: number;
  tint: InkTint;
  seed: number;
}

export class Ink {
  private puffs: Puff[] = [];

  constructor(
    private readonly out: Float32Array,
    private readonly random: () => number,
  ) {}

  get count() {
    return this.puffs.length;
  }

  /**
   * One puff at a point, pushed along (vx, vz). `amount` is roughly how
   * opaque its middle starts (0..1).
   */
  puff(x: number, y: number, z: number, vx: number, vz: number, size: number, amount: number, tint: InkTint) {
    if (this.puffs.length >= MAX_PUFFS) this.puffs.shift();
    this.puffs.push({
      x,
      y,
      z,
      vx,
      vy: 0.015,
      vz,
      r0: size,
      r: size,
      spread: size * lerp(0.9, 1.3, this.random()),
      amount,
      tau: 0,
      age: 0,
      life: lerp(4.5, 6.5, this.random()),
      tint,
      seed: this.random() * 50,
    });
  }

  update(dt: number, flow: [number, number]) {
    for (const p of this.puffs) {
      p.age += dt;
      // A dense blob at first (the octopus's decoy), then a cloud that
      // spreads and thins; the same ink over a wider cloud is thinner
      // through the middle.
      p.r = p.r0 + p.spread * (0.35 * Math.sqrt(p.age) + 0.08 * p.age);
      const thin = (p.r0 / p.r) ** 2;
      p.tau = 8 * p.amount * thin * Math.exp(-p.age / p.life) * Math.min(1, 0.3 + p.age * 8);
      const drag = Math.exp(-dt * 2.2);
      p.vx = p.vx * drag + flow[0] * dt;
      p.vz = p.vz * drag + flow[1] * dt;
      p.vy = p.vy * drag + 0.003 * dt;
      p.x += p.vx * dt;
      p.y = Math.min(p.y + p.vy * dt, -p.r * 0.3);
      p.z += p.vz * dt;
    }
    this.puffs = this.puffs.filter((p) => p.tau > 0.03 || p.age < 0.1);
    this.pack();
  }

  private pack() {
    const o = this.out;
    o.fill(0);
    o[0] = this.puffs.length;
    this.puffs.forEach((p, i) => o.set([p.x, p.y, p.z, p.r, p.tau, p.tint, p.seed, 0], 4 + i * 8));
  }
}
