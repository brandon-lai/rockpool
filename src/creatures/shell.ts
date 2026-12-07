// Shelled molluscs dotting the rock, each in its own band of the shore:
// limpets and black nerites around the waterline, zebra top shells there and
// in the shallows, chitons under water, and periwinkles in clusters high on
// the rock, tucked in its cracks. They graze slowly, mostly at night or once
// a surge has wetted them, and sit sealed in the day sun. A touch, a fast
// hand, a surge or a prowling octopus makes them clamp down (limpets and
// chitons) or pull in (snails) for a few seconds; a hand hovering close makes
// the snails draw in their tentacles until they get used to it. Limpets
// wander off to graze and always come home to their own spot.

import { COUNTS, MESH, TERRAIN } from '../config';
import type { Ground } from '../ground';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, wrapAngle, type Vec3 } from '../math';
import body from '../shaders/shell.wgsl?raw';
import { MOUTH, type Habitat, type Point, type Senses, type Species } from './habitat';
import { clearOf, footprints, type Footprint } from './footprints';
import type { SpeciesDef } from './registry';

type Mode = 'rest' | 'graze' | 'home' | 'clamp';

interface Shell {
  x: number;
  y: number;
  z: number;
  heading: number;
  /** The way it means to go; it turns toward it slowly. */
  course: number;
  up: Vec3;
  size: number;
  /** Radius it covers on the rock, so the creepers keep off it. */
  r: number;
  variety: number;
  seed: number;
  low: number;
  high: number;
  mode: Mode;
  resume: Mode;
  timer: number;
  /** A limpet's home scar, and the way it faces there. */
  home: Point;
  homeHeading: number;
  range: number;
  pace: number;
  speed: number;
  ext: number;
  clamp: number;
  wet: number;
  wary: number;
  phase: number;
  moving: number;
  /** Seconds until the wash of the last surge reaches it. */
  washIn: number;
  washSize: number;
  blocked: number;
}

const FLOATS = 16;

const LIMPET = 0;
const NERITE = 1;
const TOP = 2;
const CHITON = 3;
const WINKLE = 4;

/** Share of each variety, then size range, shore band and grazing speed. */
const MIX = [0.22, 0.19, 0.19, 0.14, 0.26];
const SIZE: Point[] = [
  [0.03, 0.045],
  [0.02, 0.025],
  [0.025, 0.03],
  [0.035, 0.06],
  [0.012, 0.018],
];
const BAND: Point[] = [
  [-0.08, 0.06],
  [-0.01, 0.05],
  [-0.08, 0.02],
  [-0.25, -0.03],
  [0.03, 0.15],
];
const SPEED = [0.004, 0.0045, 0.0055, 0.0022, 0.003];
/** Nerites and periwinkles huddle in little groups. */
const GROUP = [1, 3, 1, 1, 4];

// The terrain is drawn as a grid of flat triangles a little coarser than its
// height texture (see terrain.wgsl); shells sit on those facets.
const [COLS, ROWS] = MESH.terrain;
const EXTEND = 1.45;

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 40, 12, true); // shell
  gridPart(v, i, 1, 3, 32, true); // foot, mantle skirt or girdle
  gridPart(v, i, 2, 4, 4, true); // tentacles
  gridPart(v, i, 3, 4, 4, true);
  gridPart(v, i, 4, 3, 6, true); // head
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

/** Largest-remainder split of `n` by the mix. */
function split(n: number): number[] {
  const raw = MIX.map((m) => m * n);
  const out = raw.map(Math.floor);
  const order = raw.map((r, k) => [r - Math.floor(r), k]).sort((a, b) => b[0] - a[0]);
  for (let k = 0; out.reduce((a, b) => a + b, 0) < n; k++) out[order[k % order.length][1]]++;
  return out;
}

/** Well inside the frame of the whole-pool view, not out at its edges. */
function inView(x: number, z: number) {
  return Math.abs(x) < 2.25 && z > -0.95 && z < 1.6;
}

/** The height of the rock as drawn, on the terrain mesh's triangles. */
function rockAt(g: Ground, x: number, z: number) {
  const cx = TERRAIN.center[0];
  const cz = TERRAIN.center[1];
  const hx = TERRAIN.half[0] * EXTEND;
  const hz = TERRAIN.half[1] * EXTEND;
  const gx = ((x - cx) / hx * 0.5 + 0.5) * (COLS - 1);
  const gz = ((z - cz) / hz * 0.5 + 0.5) * (ROWS - 1);
  const c = Math.floor(gx);
  const r = Math.floor(gz);
  const fx = gx - c;
  const fz = gz - r;
  const x0 = cx + ((c / (COLS - 1)) * 2 - 1) * hx;
  const x1 = cx + (((c + 1) / (COLS - 1)) * 2 - 1) * hx;
  const z0 = cz + ((r / (ROWS - 1)) * 2 - 1) * hz;
  const z1 = cz + (((r + 1) / (ROWS - 1)) * 2 - 1) * hz;
  if (fx + fz <= 1) {
    const h00 = g.height(x0, z0);
    return h00 + (g.height(x1, z0) - h00) * fx + (g.height(x0, z1) - h00) * fz;
  }
  const h11 = g.height(x1, z1);
  return h11 + (g.height(x0, z1) - h11) * (1 - fx) + (g.height(x1, z0) - h11) * (1 - fz);
}

class Shells implements Species {
  readonly all: Shell[] = [];
  /** The same shells, as footprints among everyone else's. */
  private readonly mine = new Set<Footprint>();
  private next = 0;

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const counts = split(kind.capacity);
    // Clusters first, so the singles fill in around them.
    for (const variety of [WINKLE, NERITE, LIMPET, TOP, CHITON]) {
      let left = counts[variety];
      while (left > 0) {
        const group = Math.min(left, GROUP[variety] === 1 ? 1 : 2 + Math.floor(h.random() * (GROUP[variety] - 1)));
        const placed = this.spawnGroup(variety, group);
        left -= Math.max(placed, 1);
      }
    }
    kind.count = this.all.length;
  }

  /** Places a group of one variety; returns how many it fitted. */
  private spawnGroup(variety: number, n: number) {
    const h = this.h;
    const [low, high] = BAND[variety];
    const sizeOf = () => lerp(SIZE[variety][0], SIZE[variety][1], h.random());
    let centre: Point | null = null;
    if (variety === WINKLE) {
      // The deepest crack of a few tries.
      let best = -Infinity;
      for (let t = 0; t < 40; t++) {
        const p = h.rockPoint(low + 0.01, high - 0.01, 200, (x, z) => this.fits(x, z, 0.02, -1));
        if (!p) continue;
        const crack = this.crack(...p);
        if (crack > best) {
          best = crack;
          centre = p;
        }
      }
    } else {
      const accept = (x: number, z: number) =>
        this.fits(x, z, SIZE[variety][1], -1) &&
        h.ground.normal(x, z, 0.02)[1] > (variety === CHITON ? 0.25 : 0.45) &&
        (variety !== CHITON || h.walls(x, z, 0.16, 0.05) >= 1 || h.random() < 0.5);
      centre = h.rockPoint(low, high, 600, accept);
    }
    if (!centre) return 0;
    let placed = 0;
    for (let k = 0; k < n; k++) {
      const size = sizeOf();
      let at: Point | null = k === 0 && this.fits(centre[0], centre[1], size, -1) ? centre : null;
      for (let t = 0; t < 40 && !at; t++) {
        const a = h.random() * Math.PI * 2;
        const r = (0.6 + h.random() * 1.6) * size * 1.6;
        const x = centre[0] + Math.cos(a) * r;
        const z = centre[1] + Math.sin(a) * r;
        const y = h.ground.height(x, z);
        if (y >= low && y <= high && this.fits(x, z, size, -1) && h.ground.normal(x, z, 0.02)[1] > 0.4) at = [x, z];
      }
      if (!at) continue;
      this.add(variety, at, size);
      placed++;
    }
    return placed;
  }

  private add(variety: number, at: Point, size: number) {
    const h = this.h;
    const y = rockAt(h.ground, ...at);
    const heading = h.random() * Math.PI * 2;
    const [low, high] = BAND[variety];
    const s: Shell = {
      x: at[0],
      y,
      z: at[1],
      heading,
      course: heading,
      up: h.ground.normal(at[0], at[1], Math.max(size * 0.6, 0.012)),
      size,
      r: 0.6 * size,
      variety,
      seed: h.random(),
      // A little slack round the band, so they can graze along its edge.
      low: low - 0.01,
      high: high + 0.01,
      mode: 'rest',
      resume: 'rest',
      timer: h.random() * 25,
      home: at,
      homeHeading: heading,
      range: 0.1 + h.random() * 0.1,
      pace: 0.75 + h.random() * 0.5,
      speed: 0,
      ext: 0,
      clamp: 0,
      // Some are still damp from the last wave.
      wet: y < -0.004 ? 1 : h.random() * 0.7,
      wary: 0,
      phase: h.random() * 10,
      moving: 0,
      washIn: 0,
      washSize: 0,
      blocked: 0,
    };
    this.all.push(s);
    this.mine.add(s);
    footprints(h).push(s);
  }

  /** Room here for a shell this big (ignoring one of them)? */
  private fits(x: number, z: number, size: number, skip: number) {
    if (!inView(x, z)) return false;
    for (let k = 0; k < this.all.length; k++) {
      if (k === skip) continue;
      const o = this.all[k];
      if (Math.hypot(o.x - x, o.z - z) < 0.6 * (o.size + size) + 0.004) return false;
    }
    // Clear of the anemones, the stars and whatever else settled here first.
    return clearOf(this.h, x, z, 0.6 * size);
  }

  /** Would a step to (x, z) take it onto someone else's ground (moving away is always fine)? */
  private intrudes(s: Shell, x: number, z: number) {
    for (const f of footprints(this.h)) {
      if (this.mine.has(f)) continue;
      const after = Math.hypot(f.x - x, f.z - z);
      if (after < f.r + s.r && after < Math.hypot(f.x - s.x, f.z - s.z)) return true;
    }
    return false;
  }

  /** How much lower this point is than the rock round it: a crack. */
  private crack(x: number, z: number) {
    const g = this.h.ground;
    let sum = 0;
    for (let a = 0; a < 8; a++) {
      const ang = (a / 8) * Math.PI * 2;
      sum += g.height(x + Math.cos(ang) * 0.035, z + Math.sin(ang) * 0.035);
    }
    return sum / 8 - g.height(x, z);
  }

  /** Distance to a point on the water plane, measured where the shell appears to be from above. */
  private seen(s: Shell, p: Point) {
    const zSeen = s.z - s.y * (s.y > 0 ? 0.73 : 0.55);
    return Math.min(Math.hypot(s.x - p[0], s.z - p[1]), Math.hypot(s.x - p[0], zSeen - p[1]));
  }

  touch(at: Point, strength: number) {
    const splash = this.h.ground.height(...at) < -0.005;
    for (const s of this.all) {
      const d = this.seen(s, at);
      if (d < 0.12 * Math.max(strength, 0.6)) this.clampDown(s);
      if (splash && d < 0.2 && s.y < 0.07) s.wet = 1;
    }
  }

  onSurge(size: number) {
    for (const s of this.all) {
      const toMouth = Math.hypot(s.x - MOUTH[0], s.z - MOUTH[1]);
      // The wash runs furthest up the rock near the mouth.
      const reach = (0.02 + 0.07 * size) * clamp(1.35 - toMouth / 1.6, 0.25, 1);
      if (s.y > reach) continue;
      s.washIn = Math.max(0.05, (s.z + 2.6) / 1.45);
      s.washSize = size;
    }
  }

  private washed(s: Shell) {
    const toMouth = Math.hypot(s.x - MOUTH[0], s.z - MOUTH[1]);
    s.wet = 1;
    const rough = s.y > -0.08 || toMouth < 0.9;
    if (rough && this.h.random() < 0.45 + 0.5 * s.washSize) this.clampDown(s);
  }

  private clampDown(s: Shell) {
    const already = s.mode === 'clamp';
    if (!already) s.resume = s.mode;
    s.mode = 'clamp';
    s.timer = Math.max(already ? s.timer : 0, 4 + this.h.random() * 4);
  }

  update(dt: number, senses: Senses) {
    const h = this.h;
    const p = senses.pointer;
    const night = senses.night;
    const n = this.all.length;
    // A few of them a frame look round for neighbours in the way.
    for (let k = 0; k < Math.min(3, n); k++) this.spaceOut(this.next++ % n);

    for (const s of this.all) {
      const submerged = s.y < -0.004;
      if (submerged) s.wet = 1;
      else s.wet = Math.max(0, s.wet - (dt * (0.5 + 0.9 * (1 - night))) / 90);
      if (s.washIn > 0) {
        s.washIn -= dt;
        if (s.washIn <= 0) this.washed(s);
      }

      const d = p ? this.seen(s, p) : Infinity;
      if (p && senses.speed > 0.6 && d < 0.15) this.clampDown(s);
      if (submerged && h.hunters.length && h.hunterNear(s.x, s.z, 0.03)) this.clampDown(s);
      // A hand hovering close: tentacles in, until they get used to it.
      const wary = d < 0.1 && senses.stillFor < 3 ? 1 : 0;
      s.wary = lerp(s.wary, wary, damp(wary > s.wary ? 6 : 0.8, dt));

      // How keen it is to graze: chitons by night, the others whenever the
      // sea covers or wets them, and never in the dry day sun.
      const drive = s.variety === CHITON ? 0.15 + 0.85 * night : submerged ? 0.45 + 0.55 * night : Math.max(0.85 * night, s.wet);
      const moist = s.wet > 0.3 || submerged;

      let speed = 0;
      let ext = 0;
      let clampTo = 0;
      let want = s.heading;
      let turnRate = 0.25;
      switch (s.mode) {
        case 'rest':
          ext = moist ? 0.3 : 0;
          s.timer -= dt * (0.3 + drive);
          if (s.timer <= 0) {
            if (drive > 0.3) {
              s.mode = 'graze';
              s.timer = 25 + h.random() * 50;
              s.course = s.variety === LIMPET ? h.random() * Math.PI * 2 : s.heading;
            } else s.timer = 6 + h.random() * 10;
          }
          break;
        case 'graze': {
          ext = 1;
          speed = SPEED[s.variety] * s.pace * (0.6 + 0.4 * drive);
          // A meandering path: the course drifts one way, then the other.
          const veer = Math.sin(h.time * 0.23 + s.seed * 40) * 0.6 + Math.sin(h.time * 0.071 + s.seed * 17);
          s.course = wrapAngle(s.course + veer * 0.05 * dt);
          // Limpets wander only so far from home.
          if (s.variety === LIMPET && Math.hypot(s.x - s.home[0], s.z - s.home[1]) > s.range) {
            s.course = Math.atan2(s.home[1] - s.z, s.home[0] - s.x);
          }
          s.course = this.inBand(s, s.course);
          want = s.course;
          s.timer -= dt;
          if (s.timer <= 0 || drive < 0.2) {
            if (s.variety === LIMPET) s.mode = 'home';
            else {
              s.mode = 'rest';
              s.timer = 20 + h.random() * 40;
            }
          }
          break;
        }
        case 'home': {
          ext = 1;
          const dx = s.home[0] - s.x;
          const dz = s.home[1] - s.z;
          const dist = Math.hypot(dx, dz);
          if (dist > 0.0015) {
            want = Math.atan2(dz, dx);
            const look = Math.max(s.size * 0.8, 0.02);
            if (this.intrudes(s, s.x + Math.cos(want) * look, s.z + Math.sin(want) * look)) want = this.inBand(s, want);
            turnRate = 0.6;
            speed = Math.min(SPEED[s.variety] * s.pace, dist * 0.6);
          } else {
            // Settles back into its scar facing the way it always does.
            want = s.homeHeading;
            turnRate = 0.4;
            if (Math.abs(wrapAngle(want - s.heading)) < 0.03) {
              s.mode = 'rest';
              s.timer = 30 + h.random() * 60;
            }
          }
          break;
        }
        case 'clamp':
          clampTo = 1;
          s.timer -= dt;
          if (s.timer <= 0) {
            // Then carries on with whatever it was doing.
            s.mode = s.resume === 'clamp' ? 'rest' : s.resume;
            s.timer = s.mode === 'graze' ? 15 + h.random() * 30 : 6 + h.random() * 10;
          }
          break;
      }
      if (s.blocked > 0) {
        s.blocked -= dt;
        speed = 0;
      }

      const turn = wrapAngle(want - s.heading);
      // Facing well away from where it means to go, it all but stops to turn.
      if (Math.abs(turn) > 0.7) {
        speed *= 0.25;
        turnRate = Math.max(turnRate, 0.5);
      }
      // Out only once the foot is out; it pulls in much faster than it comes out.
      const ready = clamp((s.ext - 0.35) / 0.4, 0, 1) * (1 - s.clamp);
      if (s.mode === 'graze' || s.mode === 'home') s.heading = wrapAngle(s.heading + clamp(turn, -turnRate * dt, turnRate * dt) * ready);
      s.speed = lerp(s.speed, speed * ready, damp(2, dt));
      s.ext = lerp(s.ext, ext * (1 - s.clamp), damp(ext < s.ext ? 9 : 0.6, dt));
      s.clamp = lerp(s.clamp, clampTo, damp(clampTo > s.clamp ? 14 : 1.1, dt));
      s.moving = lerp(s.moving, s.speed > 0.0004 ? 1 : 0, damp(2, dt));

      if (s.speed > 1e-5) {
        const step = s.speed * dt * Math.max(s.up[1], 0.35);
        s.x += Math.cos(s.heading) * step;
        s.z += Math.sin(s.heading) * step;
        s.phase += (step / s.size) * 7;
        s.y = rockAt(h.ground, s.x, s.z);
        const nrm = h.ground.normal(s.x, s.z, Math.max(s.size * 0.6, 0.012));
        const k = damp(3, dt);
        const ux = lerp(s.up[0], nrm[0], k);
        const uy = lerp(s.up[1], nrm[1], k);
        const uz = lerp(s.up[2], nrm[2], k);
        const l = Math.hypot(ux, uy, uz) || 1;
        s.up[0] = ux / l;
        s.up[1] = uy / l;
        s.up[2] = uz / l;
      }
    }
    this.pack();
  }

  /** The heading nearest `want` that keeps it on rock in its band, and off others' ground. */
  private inBand(s: Shell, want: number) {
    const g = this.h.ground;
    const look = Math.max(s.size * 0.8, 0.02);
    for (const off of [0, 0.4, -0.4, 0.8, -0.8, 1.3, -1.3, 1.9, -1.9, 2.6, -2.6, Math.PI]) {
      const a = want + off;
      const x = s.x + Math.cos(a) * look;
      const z = s.z + Math.sin(a) * look;
      const y = g.height(x, z);
      if (y >= s.low && y <= s.high && inView(x, z) && g.normal(x, z, 0.02)[1] > 0.2 && !this.intrudes(s, x, z)) return a;
    }
    return want + Math.PI;
  }

  /** One shell looks round: a grazer turns away from a neighbour in its path. */
  private spaceOut(i: number) {
    const s = this.all[i];
    if (s.speed < 1e-5) return;
    for (let k = 0; k < this.all.length; k++) {
      if (k === i) continue;
      const o = this.all[k];
      const dx = o.x - s.x;
      const dz = o.z - s.z;
      const d = Math.hypot(dx, dz);
      if (d > 0.6 * (o.size + s.size) + 0.01) continue;
      const toward = Math.cos(s.heading) * dx + Math.sin(s.heading) * dz > 0;
      if (!toward) continue;
      if (s.mode === 'home') s.blocked = 2;
      else {
        // It stops, and turns away before going on.
        s.course = wrapAngle(Math.atan2(-dz, -dx) + (this.h.random() - 0.5));
        s.blocked = 1.5;
      }
    }
  }

  private pack() {
    const out = this.kind.data;
    for (let i = 0; i < this.all.length; i++) {
      const s = this.all[i];
      const o = i * FLOATS;
      out[o] = s.x;
      out[o + 1] = s.y;
      out[o + 2] = s.z;
      out[o + 3] = s.heading;
      out[o + 4] = s.up[0];
      out[o + 5] = s.up[1];
      out[o + 6] = s.up[2];
      out[o + 7] = s.size;
      out[o + 8] = s.variety + s.seed * 0.999;
      out[o + 9] = s.ext;
      out[o + 10] = s.clamp;
      out[o + 11] = s.wet;
      out[o + 12] = s.phase;
      out[o + 13] = s.moving;
      out[o + 14] = s.wary;
      out[o + 15] = 0;
    }
  }
}

export const shells: SpeciesDef = {
  label: 'shells',
  code: `const ROCK_GRID = vec2f(${COLS}.0, ${ROWS}.0);\n${body}`,
  mesh,
  count: COUNTS.shells,
  floats: FLOATS,
  make: (kind, habitat) => new Shells(kind, habitat),
};
