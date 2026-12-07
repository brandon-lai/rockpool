// Fry: a school of juvenile silversides and mullet cruising the open, deeper
// water of the pool. They hold together and wheel, their silver flanks
// flashing as they bank; burst apart from a fast hand, a touch or the
// octopus and re-form; hover in a loose cloud facing a still hand; and now
// and then one rises and dimples the surface. Drawn by fish.wgsl as its
// variety 4.

import { COUNTS } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, smoothstep, wrapAngle } from '../math';
import fishCode from '../shaders/fish.wgsl?raw';
import type { Habitat, Point, Senses, Species } from './habitat';
import type { SpeciesDef } from './registry';

type Mode = 'school' | 'mill' | 'hover';

interface Fry {
  x: number;
  y: number;
  z: number;
  heading: number;
  speed: number;
  turn: number;
  length: number;
  seed: number;
  phase: number;
  amp: number;
  bend: number;
  pitch: number;
  roll: number;
  flare: number;
  /** Where it swims in the school's depth, 0 high to 1 low. */
  layer: number;
  /** Its place round a still hand: an angle off the school's side, and how far. */
  slot: number;
  reach: number;
  /** A flash expansion: how hard it is darting, which way, and how long until it goes. */
  dart: number;
  dartDir: number;
  dartIn: number;
  /** A quick roll that flashes its flank (0 when not rolling). */
  flash: number;
  flashSign: number;
  flashIn: number;
  /** Seconds left of a rise to the surface. */
  rising: number;
}

/** The Fish struct fish.wgsl reads. */
const FLOATS = 16;
const VARIETY = 4;
const CRUISE = 0.14;
const DART = 1.1;
/** The least water they swim in. */
const DEPTH = 0.06;

/** The same part layout as the resident fish's mesh, at a fry's detail. */
function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 32, 14, true);
  gridPart(v, i, 1, 12, 2);
  gridPart(v, i, 2, 6, 8);
  gridPart(v, i, 3, 3, 4);
  gridPart(v, i, 4, 3, 4);
  gridPart(v, i, 5, 6, 2);
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

class School implements Species {
  private all: Fry[] = [];
  private mode: Mode = 'school';
  private goal: Point;
  private goalTimer = 0;
  private millDir = 1;
  /** Seconds left of the alarm after a burst, and what set it off. */
  private alarm = 0;
  private threat: Point = [0, 0];
  private sinceBurst = 10;
  private hoverAngle = 0;
  private dimpleIn = 4;
  /** How shaken loose the school is by a surge, fading once it has passed. */
  private shaken = 0;

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const g = h.ground;
    const home = h.poolPoint(0.25) ?? h.poolPoint(0.12) ?? [0, 0.4];
    const heading = h.random() * Math.PI * 2;
    for (let k = 0; k < kind.capacity; k++) {
      let x = home[0];
      let z = home[1];
      for (let t = 0; t < 20; t++) {
        const a = h.random() * Math.PI * 2;
        const r = Math.sqrt(h.random()) * 0.16;
        if (g.inPool(home[0] + Math.cos(a) * r, home[1] + Math.sin(a) * r, DEPTH + 0.02)) {
          x = home[0] + Math.cos(a) * r;
          z = home[1] + Math.sin(a) * r;
          break;
        }
      }
      const layer = h.random();
      this.all.push({
        x,
        y: lerp(-0.05, -0.13, layer),
        z,
        heading: heading + (h.random() - 0.5) * 0.4,
        speed: CRUISE,
        turn: 0,
        length: lerp(0.07, 0.09, h.random()),
        seed: h.random() * 50,
        phase: h.random() * 6,
        amp: 0.05,
        bend: 0,
        pitch: 0,
        roll: 0,
        flare: 0.2,
        layer,
        slot: (h.random() * 2 - 1) * 1.1,
        reach: lerp(0.22, 0.4, h.random()),
        dart: 0,
        dartDir: 0,
        dartIn: 0,
        flash: 0,
        flashSign: 1,
        flashIn: 1 + h.random() * 8,
        rising: 0,
      });
    }
    this.goal = home;
  }

  get curious() {
    return this.mode === 'hover';
  }

  touch(at: Point, strength: number) {
    const reach = 0.6 * Math.max(strength, 0.7);
    if (this.all.some((f) => Math.hypot(f.x - at[0], f.z - at[1]) < reach)) this.burst(at);
  }

  onSurge() {}

  update(dt: number, senses: Senses) {
    const n = this.all.length;
    if (!n) return;
    const h = this.h;
    const g = h.ground;
    const p = senses.pointer;
    const night = senses.night;

    let cx = 0;
    let cz = 0;
    for (const f of this.all) {
      cx += f.x;
      cz += f.z;
    }
    cx /= n;
    cz /= n;

    this.sinceBurst += dt;
    this.alarm = Math.max(0, this.alarm - dt);

    // A fast hand or the octopus close by bursts the whole school apart.
    if (p && senses.speed > 0.6 && this.sinceBurst > 0.5 && this.all.some((f) => Math.hypot(f.x - p[0], f.z - p[1]) < 0.45)) this.burst(p);
    if (this.sinceBurst > 2.5) {
      for (const f of this.all) {
        const hunter = h.hunterNear(f.x, f.z, 0.15);
        if (hunter) {
          this.burst([hunter.x, hunter.z]);
          break;
        }
      }
    }

    // A still hand over open water draws them round it.
    const hover = !!p && senses.stillFor > 1 && g.height(p[0], p[1]) < -0.08 && this.alarm < 1.2 && Math.hypot(cx - p[0], cz - p[1]) < 1.3;
    if (hover && this.mode !== 'hover') {
      this.mode = 'hover';
      this.hoverAngle = Math.atan2(cz - p![1], cx - p![0]);
    } else if (!hover && this.mode === 'hover') {
      this.mode = 'school';
      this.goalTimer = 0;
    }

    this.goalTimer -= dt;
    if (this.mode !== 'hover' && (this.goalTimer <= 0 || (this.mode === 'school' && Math.hypot(this.goal[0] - cx, this.goal[1] - cz) < 0.2))) {
      this.pickGoal(cx, cz);
    }

    // Now and then one rises and dimples the surface.
    this.dimpleIn -= dt;
    if (this.dimpleIn <= 0) {
      this.dimpleIn = 3 + h.random() * 3;
      const f = this.all[Math.floor(h.random() * n)];
      if (this.alarm <= 0 && f.dart < 0.05 && g.height(f.x, f.z) < -0.1) f.rising = 1.6;
    }

    const cruise = CRUISE * lerp(1, 0.5, night);
    const sepR = lerp(0.075, 0.11, night);
    const surge = senses.surge;
    // A surge tumbles the school loose; it closes up again once it passes.
    const tumble = smoothstep(0.08, 0.35, surge);
    this.shaken = Math.max(this.shaken - dt / 4, tumble);
    const cohesion = (this.alarm > 0 && this.sinceBurst > 0.4 ? 5 : 2.2) * lerp(1, 0.55, night) * (1 - 0.75 * tumble);

    for (const f of this.all) {
      let sx = 0;
      let sz = 0;
      let ax = 0;
      let az = 0;
      let mx = 0;
      let mz = 0;
      let count = 0;
      for (const o of this.all) {
        if (o === f) continue;
        const dx = f.x - o.x;
        const dz = f.z - o.z;
        const d = Math.hypot(dx, dz);
        const d3 = Math.hypot(d, (f.y - o.y) * 1.5);
        if (d3 < sepR && d > 1e-5) {
          sx += (dx / d) * (1 - d3 / sepR);
          sz += (dz / d) * (1 - d3 / sepR);
        }
        if (d < 0.45) {
          ax += Math.cos(o.heading);
          az += Math.sin(o.heading);
          mx += o.x;
          mz += o.z;
          count++;
        }
      }

      // Where it would go: the school's way, its neighbours, and away from danger.
      let wx = 0;
      let wz = 0;
      let speed = cruise;
      let turnLimit = 3;
      let facing: number | null = null;
      // Near its place by a still hand it holds there, facing the hand,
      // sculling into place rather than swimming round to it.
      let hold: Point | null = null;
      let holding = 0;
      if (this.mode === 'hover' && p) {
        const [tx, tz] = this.slot(f, p);
        const d = Math.hypot(tx - f.x, tz - f.z);
        holding = 1 - smoothstep(0.05, 0.14, d);
        wx += ((tx - f.x) / Math.max(d, 0.04)) * 1.6;
        wz += ((tz - f.z) / Math.max(d, 0.04)) * 1.6;
        speed = clamp(d * 1.8, 0, cruise * 1.3) * (1 - holding * 0.85);
        turnLimit = 4;
        if (holding > 0.3) {
          facing = Math.atan2(p[1] - f.z, p[0] - f.x);
          hold = [tx + sx * 0.03, tz + sz * 0.03];
        }
      } else if (this.mode === 'mill') {
        const dx = f.x - this.goal[0];
        const dz = f.z - this.goal[1];
        const d = Math.hypot(dx, dz) || 1;
        const r = 0.1 + n * 0.008;
        // Round the centre, pulled in or out toward the ring.
        wx += (-dz / d) * this.millDir + (dx / d) * (r - d) * 5;
        wz += (dx / d) * this.millDir + (dz / d) * (r - d) * 5;
        speed = cruise * 0.85;
      } else {
        const dx = this.goal[0] - f.x;
        const dz = this.goal[1] - f.z;
        const d = Math.hypot(dx, dz) || 1;
        wx += (dx / d) * 0.7;
        wz += (dz / d) * 0.7;
      }
      if (count) {
        const al = Math.hypot(ax, az) || 1;
        const align = this.mode === 'hover' ? 0.2 : 1;
        wx += (ax / al) * align;
        wz += (az / al) * align;
        const ox = mx / count - f.x;
        const oz = mz / count - f.z;
        if (this.mode !== 'hover') {
          wx += ox * cohesion;
          wz += oz * cohesion;
        }
        // A straggler hurries to catch up.
        speed *= 1 + clamp((Math.hypot(ox, oz) - 0.12) / 0.25, 0, 0.8);
      } else if (this.mode !== 'hover') {
        // Lost: back to the rest.
        wx += (cx - f.x) * 4;
        wz += (cz - f.z) * 4;
        speed *= 1.6;
      }
      // Re-forming after a scare or a surge: back to the school's middle, fast.
      const regroup = this.mode === 'hover' ? 0 : Math.max(this.alarm > 0 ? smoothstep(0.5, 0.9, this.sinceBurst) : 0, this.shaken - tumble);
      if (regroup > 0) {
        const rx = cx - f.x;
        const rz = cz - f.z;
        const rd = Math.hypot(rx, rz);
        if (rd > 0.08) {
          wx += (rx / rd) * 1.8 * regroup;
          wz += (rz / rd) * 1.8 * regroup;
          speed *= 1 + clamp((rd - 0.08) / 0.3, 0, 1) * 0.8 * regroup;
          turnLimit += 5 * regroup;
        }
      }
      wx += sx * 2.6;
      wz += sz * 2.6;
      if (this.alarm > 0) {
        const dx = f.x - this.threat[0];
        const dz = f.z - this.threat[1];
        const d = Math.hypot(dx, dz) || 1;
        // The fright passes in under a second; then they close up again.
        const push = smoothstep(2.2, 2.7, this.alarm) * clamp(1.4 - d * 1.6, 0, 1) * 3;
        wx += (dx / d) * push;
        wz += (dz / d) * push;
        speed *= 1.5;
      }
      for (const hunter of h.hunters) {
        const dx = f.x - hunter.x;
        const dz = f.z - hunter.z;
        const d = Math.hypot(dx, dz) || 1;
        const push = clamp((hunter.reach + 0.35 - d) / 0.2, 0, 1) * 2.5;
        wx += (dx / d) * push;
        wz += (dz / d) * push;
      }
      // In a surge they head into the flow while it sweeps them back.
      wz -= surge * 1.4;

      let want = facing ?? Math.atan2(wz, wx);

      // A flash expansion: each darts off in turn as the alarm spreads.
      if (f.dartIn > 0) {
        f.dartIn -= dt;
        if (f.dartIn <= 0) f.dart = 1;
      }
      if (f.dart > 0.04) {
        want = f.dartDir;
        turnLimit = 22;
        speed = lerp(speed, DART, f.dart);
        f.dart *= Math.exp(-dt * 3.4);
      } else {
        f.dart = 0;
      }
      if (facing === null || f.dart > 0) want = h.clearWay(f.x, f.z, want, 0.08 + f.speed * 0.3, DEPTH + 0.01);
      if (f.dart > 0) f.dartDir = want;

      const delta = clamp(wrapAngle(want - f.heading), -turnLimit * dt, turnLimit * dt);
      f.heading = wrapAngle(f.heading + delta);
      f.turn = lerp(f.turn, delta / Math.max(dt, 1e-4), damp(f.dart > 0 ? 20 : 6, dt));
      speed *= 1 + 0.12 * Math.sin(h.time * 1.9 + f.seed);
      f.speed = lerp(f.speed, speed, damp(f.dart > 0 ? 30 : speed > f.speed ? 5 : 3, dt));

      // Moving: sliding along a wall rather than out of the water.
      // The flow carries each a little differently.
      const carry = surge * (0.7 + 0.35 * Math.sin(h.time * 1.7 + f.seed * 3.1));
      const sway = surge * 0.15 * Math.sin(h.time * 2.3 + f.seed * 7.3);
      const nx = f.x + Math.cos(f.heading) * f.speed * dt + sway * dt;
      const nz = f.z + Math.sin(f.heading) * f.speed * dt + carry * dt;
      if (g.inPool(nx, nz, DEPTH)) {
        f.x = nx;
        f.z = nz;
      } else if (g.inPool(nx, f.z, DEPTH)) {
        f.x = nx;
      } else if (g.inPool(f.x, nz, DEPTH)) {
        f.z = nz;
      } else {
        f.heading = wrapAngle(f.heading + Math.PI * 0.5);
        f.speed *= 0.5;
      }
      if (hold) {
        const k = (1 - Math.exp(-dt * 1.5)) * holding;
        const hx = f.x + (hold[0] - f.x) * k;
        const hz = f.z + (hold[1] - f.z) * k;
        if (g.inPool(hx, hz, DEPTH)) {
          f.x = hx;
          f.z = hz;
        }
      }

      // Depth: layered through mid-water, lower and looser at night.
      const bed = g.height(f.x, f.z);
      let ty = lerp(-0.05, -0.14, f.layer) + Math.sin(h.time * 0.5 + f.seed) * 0.01;
      ty = lerp(ty, bed + 0.05, night * 0.7);
      if (this.mode === 'hover') ty = lerp(-0.045, -0.09, f.layer);
      ty = Math.min(ty, -0.04);
      if (f.rising > 0) {
        f.rising -= dt;
        ty = -0.006;
        if (f.y > -0.012) {
          const nose = f.length * 0.42;
          h.drops.push([f.x + Math.cos(f.heading) * nose, f.z + Math.sin(f.heading) * nose, 0.008, 0.0005]);
          f.rising = 0;
        }
      }
      ty = Math.max(ty, bed + 0.03);
      const oldY = f.y;
      f.y = lerp(f.y, ty, damp(f.rising > 0 ? 2.5 : 1.2, dt));
      const climb = (f.y - oldY) / Math.max(dt, 1e-4);
      f.pitch = lerp(f.pitch, clamp(Math.atan2(climb, Math.max(f.speed, 0.06)), -0.6, 0.6), damp(5, dt));

      // Swimming: the tail beats faster the faster it goes.
      f.phase += dt * Math.min(9 + f.speed * 90, 55);
      const amp = f.dart > 0.1 ? 0.13 : this.mode === 'hover' && f.speed < 0.04 ? 0.02 : lerp(0.035, 0.07, clamp(f.speed / 0.25, 0, 1));
      f.amp = lerp(f.amp, amp, damp(6, dt));
      f.bend = lerp(f.bend, clamp(-f.turn * 0.08, -0.6, 0.6), damp(8, dt));
      f.flare = lerp(f.flare, this.mode === 'hover' && f.speed < 0.06 ? 1 : 0.15, damp(4, dt));

      // Banking into turns, and now and then a quick roll that flashes the
      // flank at the sky.
      f.flashIn -= dt;
      if (f.flashIn <= 0 && f.flash === 0) {
        f.flash = 1e-4;
        f.flashSign = h.random() < 0.5 ? -1 : 1;
        f.flashIn = lerp(3, 9, h.random()) * (1 + night);
      }
      if (f.flash > 0) {
        f.flash += dt / 0.5;
        if (f.flash >= 1) f.flash = 0;
      }
      const flashRoll = Math.sin(f.flash * Math.PI) * f.flashSign * 1.15;
      f.roll = lerp(f.roll, clamp(f.turn * 0.3, -1.1, 1.1) + flashRoll, damp(10, dt));
    }
    this.pack();
  }

  /** The way the school is going next: open, deep water, or a mill where it is. */
  private pickGoal(cx: number, cz: number) {
    const h = this.h;
    if (this.mode === 'school' && h.random() < 0.25) {
      this.mode = 'mill';
      this.goal = [cx, cz];
      this.millDir = h.random() < 0.5 ? -1 : 1;
      this.goalTimer = 5 + h.random() * 4;
      return;
    }
    this.mode = 'school';
    let best: Point | null = null;
    let bestScore = -Infinity;
    for (let t = 0; t < 12; t++) {
      const q = h.poolPoint(0.2, 1, 40);
      if (!q) continue;
      const d = Math.hypot(q[0] - cx, q[1] - cz);
      if (d < 0.35) continue;
      const score = -h.ground.height(...q) * 2 - Math.abs(d - 0.9) - (h.hunterNear(q[0], q[1], 0.5) ? 5 : 0) + h.random() * 0.4;
      if (score > bestScore) {
        bestScore = score;
        best = q;
      }
    }
    this.goal = best ?? [cx, cz];
    this.goalTimer = 8 + h.random() * 8;
  }

  /** Its place in the loose cloud round a still hand, in the water. */
  private slot(f: Fry, p: Point): Point {
    const g = this.h.ground;
    const wobble = Math.sin(this.h.time * 0.6 + f.seed) * 0.15;
    for (const off of [0, 0.5, -0.5, 1, -1, 1.6, -1.6, 2.3, -2.3, 3.1]) {
      const a = this.hoverAngle + f.slot + wobble + off;
      for (const r of [f.reach, 0.22]) {
        const x = p[0] + Math.cos(a) * r;
        const z = p[1] + Math.sin(a) * r;
        if (g.inPool(x, z, DEPTH + 0.02)) return [x, z];
      }
    }
    return [f.x, f.z];
  }

  /** A flash expansion: every fish darts straight away from `from`, the nearest first. */
  private burst(from: Point) {
    const h = this.h;
    this.sinceBurst = 0;
    this.alarm = 3;
    this.threat = from;
    if (this.mode === 'hover') this.mode = 'school';
    let cx = 0;
    let cz = 0;
    for (const f of this.all) {
      const d = Math.hypot(f.x - from[0], f.z - from[1]);
      f.dartDir = Math.atan2(f.z - from[1], f.x - from[0]) + (h.random() - 0.5) * 0.5;
      f.dartIn = Math.min(d / 4, 0.25) + 0.01;
      f.rising = 0;
      cx += f.x / this.all.length;
      cz += f.z / this.all.length;
    }
    // Re-forming, they head on the way they were scattered.
    const away = Math.atan2(cz - from[1], cx - from[0]);
    let bestA = away;
    let bestRun = 0;
    for (const off of [0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2]) {
      const run = h.clearRun(cx, cz, away + off, 0.7, 0.15) * (1 - Math.abs(off) * 0.2);
      if (run > bestRun) {
        bestRun = run;
        bestA = away + off;
      }
    }
    this.mode = 'school';
    this.goal = [cx + Math.cos(bestA) * bestRun * 0.8, cz + Math.sin(bestA) * bestRun * 0.8];
    this.goalTimer = 6;
  }

  private pack() {
    const out = this.kind.data;
    this.all.forEach((f, i) => {
      out.set(
        [
          f.x, f.y, f.z, f.heading,
          f.length, f.phase, f.amp, f.bend,
          f.pitch, f.seed, VARIETY, f.flare,
          f.roll, f.dart, 0, 0,
        ],
        i * FLOATS,
      );
    });
  }
}

export const fry: SpeciesDef = {
  label: 'fry',
  code: fishCode,
  mesh,
  count: COUNTS.fry,
  floats: FLOATS,
  make: (kind, habitat) => new School(kind, habitat),
};
