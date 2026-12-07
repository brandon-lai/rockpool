// Sea urchins: purple urchins sitting in hollows they have ground into the
// rock, sometimes wearing a scrap of shell or weed; long-spined black urchins
// that keep to a crevice by day and wander at night; and small green
// urchins. Their spines never stop moving. They swing round to point at a
// still hand, bristle toward a touch and relax again slowly, lean with a
// surge while the urchin stays clamped down, and the urchins creep about
// grazing the rock.

import { COUNTS } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, type Vec3 } from '../math';
import code from '../shaders/urchin.wgsl?raw';
import { clearOf, footprints } from './footprints';
import { MOUTH, type Habitat, type Point, type Senses, type Species } from './habitat';
import type { SpeciesDef } from './registry';

type Mode = 'rest' | 'graze' | 'forage' | 'home';

interface Urchin {
  x: number;
  y: number;
  z: number;
  up: Vec3;
  /** Radius of the test at its widest. */
  R: number;
  spine: number;
  /** Radius it covers on the rock, spines and all. */
  r: number;
  variety: number;
  seed: number;
  /** 0 none, 1 a piece of shell, 2 a scrap of weed, held on top. */
  camo: number;
  hollow: number;
  home: Point;
  mode: Mode;
  timer: number;
  target: Point;
  speed: number;
  walk: number;
  /** Where the spines point when it leans or bristles. */
  focus: Vec3;
  lean: number;
  answering: boolean;
  bristle: number;
  alarm: number;
  alarmLevel: number;
  feet: number;
  flow: [number, number];
}

const FLOATS = 20;
const SPINES = 128;
const FEET = 10;
// Purple urchins come in twos and threes; the others keep apart.
const VARIETIES = [0, 0, 0, 1, 2, 0, 0, 2, 1];
const STILL_REACH = 0.2;

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 12, 25, true);
  for (let k = 0; k < SPINES; k++) gridPart(v, i, 1 + k, 2, 4, true);
  for (let k = 0; k < FEET; k++) gridPart(v, i, 1 + SPINES + k, 7, 4, true);
  gridPart(v, i, 1 + SPINES + FEET, 8, 4);
  gridPart(v, i, 2 + SPINES + FEET, 5, 25, true);
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

class Urchins implements Species {
  private all: Urchin[] = [];

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const g = h.ground;
    let anchor: Point | null = null;
    for (let k = 0; k < kind.capacity; k++) {
      const variety = VARIETIES[k % VARIETIES.length];
      const grouped = variety === 0 && k % VARIETIES.length > 0 && VARIETIES[(k % VARIETIES.length) - 1] === 0;
      const R = variety === 1 ? lerp(0.03, 0.04, h.random()) : variety === 0 ? lerp(0.025, 0.035, h.random()) : lerp(0.025, 0.0325, h.random());
      const spine = R * (variety === 1 ? lerp(4.2, 5.4, h.random()) : variety === 0 ? lerp(0.95, 1.15, h.random()) : lerp(0.65, 0.8, h.random()));
      const r = R + spine * (variety === 1 ? 0.55 : 0.8);
      const p: Point | null = (grouped && anchor ? this.beside(anchor, r) : null) ?? this.site(variety, r);
      if (!p) continue;
      if (variety === 0 && !grouped) anchor = p;
      const n = g.normal(p[0], p[1], 0.05);
      // A purple urchin on a flat floor has usually worn itself a hollow.
      const hollow = variety === 0 && n[1] > 0.9 && h.random() < 0.8 ? 1 : 0;
      const c = h.random();
      const camo = variety === 1 ? 0 : variety === 0 ? (c < 0.4 ? 1 : c < 0.6 ? 2 : 0) : c < 0.3 ? 1 : c < 0.45 ? 2 : 0;
      const u: Urchin = {
        x: p[0],
        y: g.height(...p),
        z: p[1],
        up: n,
        R,
        spine,
        r,
        variety,
        seed: h.random() * 50,
        camo,
        hollow,
        home: p,
        mode: 'rest',
        timer: 5 + h.random() * 30,
        target: p,
        speed: 0,
        walk: h.random() * 10,
        focus: [p[0], 0, p[1]],
        lean: 0,
        answering: false,
        bristle: 0,
        alarm: 0,
        alarmLevel: 0,
        feet: 0.8,
        flow: [0, 0],
      };
      this.all.push(u);
      footprints(h).push(u);
    }
    kind.count = this.all.length;
  }

  get curious() {
    return this.all.some((u) => u.answering && u.lean > 0.5);
  }

  touch(at: Point, strength: number) {
    for (const u of this.all) {
      const d = Math.hypot(u.x - at[0], u.z - at[1]);
      const reach = 0.15 + u.spine * 0.35;
      if (d < reach * clamp(strength, 0.7, 1.3)) this.alarm(u, at, 1, 1.4);
      else if (d < reach + 0.2) this.alarm(u, at, 0.4, 0.5);
    }
  }

  onSurge() {}

  update(dt: number, senses: Senses) {
    const h = this.h;
    const g = h.ground;
    const p = senses.pointer;
    const handIn = !!p && g.height(p[0], p[1]) < -0.02;
    const still = handIn && senses.stillFor > 0.6;
    const fast = handIn && senses.speed > 0.6;

    for (const u of this.all) {
      const reach = STILL_REACH + u.spine * 0.25;
      const dh = p ? Math.hypot(p[0] - u.x, p[1] - u.z) : Infinity;
      // A shadow or a hand held still nearby: the spines swing to point at it.
      u.answering = still && dh < reach;
      if (u.answering && u.alarm <= 0) this.aim(u, p!);
      // A hand sweeping past makes them flinch toward it.
      if (fast && dh < reach + 0.05) this.alarm(u, p!, 0.5, 0.35);
      u.lean = lerp(u.lean, u.answering ? 1 : 0, damp(u.answering ? 1.5 : 0.8, dt));

      u.alarm = Math.max(0, u.alarm - dt);
      if (u.alarm <= 0) u.alarmLevel = 0;
      // Bristling takes a fifth of a second; relaxing takes a few seconds.
      const bristle = u.alarmLevel;
      u.bristle = lerp(u.bristle, bristle, damp(bristle > u.bristle ? 16 : 0.7, dt));

      // The surge pushes in from the sea, rocking to and fro as it goes.
      const dx = u.x - MOUTH[0];
      const dz = u.z - MOUTH[1];
      const dm = Math.hypot(dx, dz) || 1;
      const push = h.surge * 0.9 * Math.max(0.3, 1 - dm / 3) * (0.7 + 0.3 * Math.sin(h.time * 2.3 + u.seed));
      const drift = 0.035;
      u.flow = [(dx / dm) * push + Math.sin(h.time * 0.37 + u.seed) * drift, (dz / dm) * push + Math.cos(h.time * 0.31 + u.seed * 1.3) * drift];

      // Tube feet reach out to feel about, and whip back in when disturbed.
      const feet = u.bristle > 0.25 || h.surge > 0.35 ? 0.06 : u.answering ? 0.55 : 0.72 + 0.28 * h.night;
      u.feet = lerp(u.feet, feet, damp(feet < u.feet ? 6 : 0.3, dt));

      this.creep(u, dt);
    }
    this.pack();
  }

  private alarm(u: Urchin, at: Point, level: number, hold: number) {
    if (u.alarm <= 0 || level >= u.alarmLevel) this.aim(u, at);
    u.alarmLevel = Math.max(u.alarmLevel, level);
    u.alarm = Math.max(u.alarm, hold);
  }

  /** Point the spines at a hand: toward it across the rock, and up a little. */
  private aim(u: Urchin, at: Point) {
    u.focus = [at[0], Math.min(-0.004, u.y + u.R * 1.3 + u.spine * 0.6), at[1]];
  }

  /** Grazing creep by day; the long-spined ones go foraging at night. */
  private creep(u: Urchin, dt: number) {
    const h = this.h;
    const g = h.ground;
    const dist = Math.hypot(u.target[0] - u.x, u.target[1] - u.z);
    let speed = 0;
    switch (u.mode) {
      case 'rest':
        u.timer -= dt;
        if (u.variety === 1 && h.night > 0.55) {
          u.mode = 'forage';
          u.target = this.wander(u, 0.55);
        } else if (u.timer <= 0) {
          u.timer = 20 + h.random() * 40;
          if (!u.hollow) {
            u.mode = 'graze';
            u.target = this.wander(u, u.variety === 1 ? 0.1 : 0.3);
          }
        }
        break;
      case 'graze':
        speed = 0.004;
        u.timer -= dt;
        if (u.timer <= 0 || dist < 0.01) {
          u.mode = 'rest';
          u.timer = 20 + h.random() * 40;
        }
        break;
      case 'forage':
        speed = 0.013;
        if (h.night < 0.4) {
          u.mode = 'home';
          u.target = u.home;
        } else if (dist < 0.02) {
          u.target = this.wander(u, 0.55);
        }
        break;
      case 'home':
        speed = 0.015;
        if (dist < 0.02) {
          u.mode = 'rest';
          u.timer = 10 + h.random() * 20;
        }
        break;
    }
    // Clamped down while bristling or riding out a surge.
    if (u.bristle > 0.3 || h.surge > 0.3) speed = 0;
    u.speed = lerp(u.speed, speed, damp(0.8, dt));
    if (u.speed > 1e-4 && dist > 1e-3) {
      const ang = Math.atan2(u.target[1] - u.z, u.target[0] - u.x);
      const nx = u.x + Math.cos(ang) * u.speed * dt;
      const nz = u.z + Math.sin(ang) * u.speed * dt;
      // Never up into the anemones' band, unless already there.
      const climbs = this.inBand(nx, nz) && !this.inBand(u.x, u.z);
      if (g.inPool(nx, nz, 0.05) && !climbs && this.roomAt(u, nx, nz)) {
        u.x = nx;
        u.z = nz;
        u.walk += u.speed * dt * 500;
      } else {
        u.target = u.mode === 'home' ? [u.x, u.z] : this.wander(u, 0.3);
      }
    }
    u.y = g.height(u.x, u.z);
    const n = g.normal(u.x, u.z, u.R * 1.5);
    const k = damp(1.5, dt);
    const up: Vec3 = [lerp(u.up[0], n[0], k), lerp(u.up[1], n[1], k), lerp(u.up[2], n[2], k)];
    const l = Math.hypot(...up) || 1;
    u.up = [up[0] / l, up[1] / l, up[2] / l];
  }

  /** Is there room here, clear of the others (moving away is always fine)? */
  private roomAt(u: Urchin, x: number, z: number) {
    for (const o of footprints(this.h)) {
      if (o === u) continue;
      const gap = (o.r + u.r) * 0.6;
      const after = Math.hypot(o.x - x, o.z - z);
      if (after < gap && after <= Math.hypot(o.x - u.x, o.z - u.z)) return false;
    }
    return true;
  }

  /** Somewhere nearby on the rock, under enough water. */
  private wander(u: Urchin, range: number): Point {
    const h = this.h;
    for (let t = 0; t < 30; t++) {
      const a = h.random() * Math.PI * 2;
      const r = range * (0.3 + 0.7 * h.random());
      const x = u.home[0] + Math.cos(a) * r;
      const z = u.home[1] + Math.sin(a) * r;
      if (h.ground.inPool(x, z, 0.07) && !this.inBand(x, z) && h.shelters.every((s) => Math.hypot(s[0] - x, s[1] - z) > 0.2)) return [x, z];
    }
    return u.home;
  }

  /**
   * A place for a new urchin: on the floor and the foot of the walls, below
   * the anemones' band; the long-spined ones tuck into a nook between walls
   * (not one of the shelters, which the octopus may have taken for a den).
   */
  private site(variety: number, r: number): Point | null {
    const h = this.h;
    const fits = (x: number, z: number, apart: number) => this.fits(x, z, r) && this.all.every((o) => Math.hypot(o.x - x, o.z - z) > apart);
    if (variety === 1) {
      const nook = h.rockPoint(-0.42, -0.14, 3000, (x, z) => fits(x, z, 0.5) && h.walls(x, z, 0.2, 0.05) >= 2);
      if (nook) return nook;
    }
    return (
      h.rockPoint(-0.4, -0.06, 3000, (x, z) => {
        if (!fits(x, z, variety === 1 ? 0.5 : 0.35)) return false;
        return variety !== 0 || h.walls(x, z, 0.25, 0.05) >= 1 || h.random() < 0.3;
      }) ?? h.poolPoint(0.08)
    );
  }

  /** Next to the first of a huddle, spines nearly touching. */
  private beside(anchor: Point, r: number): Point | null {
    const h = this.h;
    for (let t = 0; t < 60; t++) {
      const a = h.random() * Math.PI * 2;
      const d = lerp(0.08, 0.13, h.random());
      const x = anchor[0] + Math.cos(a) * d;
      const z = anchor[1] + Math.sin(a) * d;
      if (this.fits(x, z, r * 0.3) && this.all.every((o) => Math.hypot(o.x - x, o.z - z) > 0.075)) return [x, z];
    }
    return null;
  }

  /**
   * Under water deep enough, not up a steep face, below the band where the
   * anemones settle (anything shallower than ~0.2, and sloping rock to
   * ~0.24) and out of the shelters, where the octopuses keep their dens.
   */
  private fits(x: number, z: number, r: number) {
    const g = this.h.ground;
    if (!g.inPool(x, z, 0.06)) return false;
    if (this.h.shelters.some((s) => Math.hypot(s[0] - x, s[1] - z) < 0.15 + r * 0.5)) return false;
    const n = g.normal(x, z, 0.05);
    if (n[1] < 0.6) return false;
    if (this.inBand(x, z)) return false;
    for (let a = 0; a < 6; a++) {
      const ang = (a / 6) * Math.PI * 2;
      if (this.inBand(x + Math.cos(ang) * r * 0.8, z + Math.sin(ang) * r * 0.8)) return false;
    }
    return clearOf(this.h, x, z, r * 0.5);
  }

  /** In the anemones' band: shallower than ~0.2, or sloping rock to ~0.24. */
  private inBand(x: number, z: number) {
    const g = this.h.ground;
    const y = g.height(x, z);
    return y > -0.2 || (y > -0.24 && g.normal(x, z, 0.05)[1] < 0.93);
  }

  private pack() {
    const out = this.kind.data;
    this.all.forEach((u, i) => {
      out.set(
        [
          u.x, u.y, u.z, u.R,
          ...u.up, u.walk,
          ...u.focus, u.lean,
          u.bristle, u.feet, u.flow[0], u.flow[1],
          u.seed, u.variety + 4 * u.camo, u.hollow, u.spine,
        ],
        i * FLOATS,
      );
    });
  }
}

export const urchins: SpeciesDef = {
  label: 'urchins',
  code,
  mesh,
  count: COUNTS.urchins,
  floats: FLOATS,
  make: (kind, habitat) => new Urchins(kind, habitat),
};
