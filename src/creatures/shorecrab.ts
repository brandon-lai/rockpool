// Shore crabs: grapsid rock crabs of the waterline (the purple rock crab and
// the Sally Lightfoot) and the green shore crab. Each keeps to a stretch of
// rock half out of the water, grazing it claw by claw with its eyes up, and
// scuttles sideways in short bursts, wandering further at night. A still
// hand close by makes one freeze, then rear up with its claws raised and
// spread, and back off with them held up; a fast hand, a touch or a prowling
// octopus sends it dashing sideways for a crevice or deeper water, where it
// flattens with its eyes folded down. When a wave washes in, they clamp flat
// to the rock, then shake it off.

import { COUNTS } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, wrapAngle, type Vec3 } from '../math';
import code from '../shaders/shorecrab.wgsl?raw';
import { clearOf, pathClear, slide } from './footprints';
import type { Habitat, Point, Senses, Species } from './habitat';
import type { SpeciesDef } from './registry';

type Mode = 'graze' | 'walk' | 'freeze' | 'display' | 'retreat' | 'dash' | 'hide' | 'clamp' | 'shake';

interface ShoreCrab {
  x: number;
  y: number;
  z: number;
  heading: number;
  up: Vec3;
  /** Carapace width. */
  w: number;
  variety: number;
  seed: number;
  mode: Mode;
  timer: number;
  /** Pause between bursts of walking. */
  pause: number;
  /** How long the hand has been gone, while frozen. */
  calmFor: number;
  /** Its stretch of the waterline. */
  home: Point;
  target: Point;
  /** Which way it is going (world angle) and how fast. */
  travel: number;
  speed: number;
  /** Velocity in its own frame, forward and to its right, in widths/s. */
  vel: [number, number];
  turnRate: number;
  phase: number;
  stride: number;
  stepping: number;
  threat: number;
  flatten: number;
  eyes: number;
  look: number;
  lookGoal: number;
  lookTimer: number;
  feedPhase: number;
  feed: number;
  feedPause: number;
  shake: number;
  dash: number;
  /** Where the threat is. */
  away: Point;
  /** Closest it has got to where it is dashing, and how long since it last got closer. */
  best: number;
  stuck: number;
  /** Its last step. */
  moved: [number, number];
  /** Seconds until a coming wave reaches it (negative: none coming). */
  brace: number;
  braceFor: number;
  /** What to go back to once a wave has passed. */
  after: Mode;
  dropTimer: number;
}

const FLOATS = 24;
// Purple rock crab, Sally Lightfoot, green shore crab: the embed's two are
// the grapsids.
const VARIETIES = [0, 2, 1];
const WIDTH: [number, number][] = [
  [0.07, 0.09],
  [0.06, 0.08],
  [0.07, 0.09],
];
const DASH_SPEED = [0.75, 0.6, 0.9];
/** The gait's duty factor: the share of each step a foot is planted. */
const DUTY = 0.55;

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 12, 64, true); // carapace
  for (let k = 1; k <= 8; k++) gridPart(v, i, k, 14, 6, true); // walking legs
  for (let k = 9; k <= 10; k++) gridPart(v, i, k, 13, 10, true); // claws
  for (let k = 11; k <= 12; k++) gridPart(v, i, k, 6, 8, true); // moving fingers
  for (let k = 13; k <= 14; k++) gridPart(v, i, k, 6, 8, true); // eyestalks
  for (let k = 15; k <= 16; k++) gridPart(v, i, k, 3, 3); // mouthparts
  for (let k = 17; k <= 18; k++) gridPart(v, i, k, 4, 3, true); // antennae
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

class ShoreCrabs implements Species {
  private all: ShoreCrab[] = [];

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const g = h.ground;
    for (let k = 0; k < kind.capacity; k++) {
      const variety = VARIETIES[k % 3];
      const home = this.findHome();
      const [lo, hi] = WIDTH[variety];
      const w = lerp(lo, hi, h.random());
      this.all.push({
        x: home[0],
        y: g.height(...home) + w * 0.3,
        z: home[1],
        heading: h.random() * Math.PI * 2,
        up: g.normal(home[0], home[1], w * 1.2),
        w,
        variety,
        seed: h.random() * 50,
        mode: 'graze',
        timer: 2 + h.random() * 6,
        pause: 0.5,
        calmFor: 0,
        home,
        target: home,
        travel: 0,
        speed: 0,
        vel: [0, 0],
        turnRate: 0,
        phase: h.random(),
        stride: 0.35,
        stepping: 0,
        threat: 0,
        flatten: 0,
        eyes: 1,
        look: 0,
        lookGoal: 0,
        lookTimer: 0,
        feedPhase: h.random() * 4,
        feed: 1,
        feedPause: 2 + h.random() * 5,
        shake: 0,
        dash: 0,
        away: home,
        best: 0,
        stuck: 0,
        moved: [0, 0],
        brace: -1,
        braceFor: 0,
        after: 'graze',
        dropTimer: 0,
      });
    }
  }

  /** True while one is rearing up at a still hand. */
  get curious() {
    return this.all.some((c) => (c.mode === 'display' || c.mode === 'retreat') && c.threat > 0.5);
  }

  touch(at: Point, strength: number) {
    for (const c of this.all) {
      if (Math.hypot(c.x - at[0], c.z - at[1]) < 0.5 * Math.max(strength, 0.6)) this.startle(c, at);
    }
  }

  onSurge(size: number) {
    // The wave runs in from the sea toward +z; each braces just before it
    // arrives.
    for (const c of this.all) {
      c.brace = Math.max(0, (c.z + 2.6) / 1.45 - 0.6);
      c.braceFor = 1.1 + 0.8 * size + this.h.random() * 0.4;
    }
  }

  update(dt: number, senses: Senses) {
    const h = this.h;
    const p = senses.pointer;
    const night = senses.night;

    for (const c of this.all) {
      const dHand = p ? Math.hypot(p[0] - c.x, p[1] - c.z) : Infinity;
      const toHand = p ? Math.atan2(p[1] - c.z, p[0] - c.x) : 0;

      // Octopuses eat crabs; so does a grabbing hand. Pressed into its
      // crevice already, it stays put till the octopus has gone.
      if (c.mode !== 'dash' && c.mode !== 'clamp') {
        const hunter = h.hunterNear(c.x, c.z, 0.12);
        if (hunter && c.mode === 'hide') c.timer = Math.max(c.timer, 1.5);
        else if (hunter) this.startle(c, [hunter.x, hunter.z]);
        else if (p && senses.speed > 0.6 && dHand < (c.mode === 'hide' ? 0.3 : 0.45)) this.startle(c, p);
      }
      if (c.brace >= 0) {
        c.brace -= dt;
        if (c.brace < 0 && c.mode !== 'clamp') {
          c.after = c.mode === 'hide' || c.mode === 'dash' ? 'hide' : 'graze';
          c.mode = 'clamp';
          c.timer = c.braceFor;
        }
      }

      let speed = 0;
      let accel = 10;
      let want = c.heading;
      let turnRate = 2.5;
      let feed = 0;
      let threat = 0;
      let flatten = 0;
      let eyes = 1;
      let dash = 0;
      let shake = 0;
      let lookAt: number | null = null;
      const calm = !p || dHand > 0.35 || senses.speed > 0.6;

      switch (c.mode) {
        case 'graze': {
          c.feedPause -= dt;
          // Now and then it stops feeding to look about.
          feed = c.feedPause > 0 ? 1 : 0;
          if (c.feedPause < -(1 + (c.seed % 1) * 1.5)) c.feedPause = 3 + h.random() * 6;
          c.timer -= dt * (1 + night * 1.5);
          if (!calm) this.freeze(c);
          else if (c.timer <= 0) {
            const t = this.wander(c, night);
            if (t) this.walkTo(c, t);
            else c.timer = 2 + h.random() * 3;
          }
          break;
        }
        case 'walk': {
          const dx = c.target[0] - c.x;
          const dz = c.target[1] - c.z;
          const dist = Math.hypot(dx, dz);
          c.travel = Math.atan2(dz, dx);
          want = this.sideways(c, c.travel);
          // Short bursts with pauses between.
          c.timer -= dt;
          if (c.timer < -c.pause) {
            c.timer = lerp(0.7, 1.8, h.random());
            c.pause = lerp(0.4, 1.2, h.random()) * (1 - 0.5 * night);
          }
          const going = c.timer > 0 && Math.abs(wrapAngle(want - c.heading)) < 0.6;
          speed = going ? lerp(0.075, 0.12, night) * (0.85 + 0.3 * ((c.seed * 3.1) % 1)) * clamp(dist / 0.05, 0.3, 1) : 0;
          accel = 7;
          if (!calm) this.freeze(c);
          else if (dist < 0.02) {
            c.mode = 'graze';
            c.timer = lerp(5, 2, night) + h.random() * lerp(8, 4, night);
          }
          break;
        }
        case 'freeze': {
          // Stock-still, eyes up and on the hand.
          c.timer += dt;
          if (p && dHand < 0.42) lookAt = toHand;
          if (p && dHand < 0.25 && senses.stillFor > 0.4 && senses.speed < 0.3 && c.timer > 0.9) {
            c.mode = 'display';
            c.timer = 2.5 + h.random() * 1.5;
          } else if (!p || dHand > 0.42) {
            c.calmFor += dt;
            if (c.calmFor > 1.2) this.resume(c);
          } else {
            c.calmFor = 0;
            // Held too long under a hovering hand, it edges away.
            if (c.timer > 6) c.mode = 'retreat';
          }
          break;
        }
        case 'display': {
          // Rearing up to face the hand, claws raised, spread and open.
          threat = 1;
          if (p) {
            want = toHand;
            lookAt = toHand;
          }
          turnRate = 3;
          c.timer -= dt;
          if (!p || dHand > 0.42) this.freeze(c);
          else if (c.timer <= 0) c.mode = 'retreat';
          break;
        }
        case 'retreat': {
          // Backing off on a slant, still facing the hand with its claws up.
          threat = 0.85;
          if (p) {
            want = toHand;
            lookAt = toHand;
            c.travel = this.backOff(c, toHand + Math.PI);
          }
          turnRate = 3;
          speed = 0.045;
          accel = 5;
          if (!p || dHand > 0.48) this.freeze(c);
          break;
        }
        case 'dash': {
          dash = 1;
          eyes = 0.75;
          flatten = 0.15;
          accel = 22;
          turnRate = 12;
          const dx = c.target[0] - c.x;
          const dz = c.target[1] - c.z;
          const dist = Math.hypot(dx, dz);
          c.travel = Math.atan2(dz, dx);
          want = this.sideways(c, c.travel);
          speed = DASH_SPEED[c.variety] * clamp(dist / 0.08, 0.35, 1);
          c.timer -= dt;
          // Wedged against something it can't get round, it gives up and hides where it is.
          if (dist < c.best - 0.004) {
            c.best = dist;
            c.stuck = 0;
          } else c.stuck += dt;
          if (dist < 0.03 || c.timer <= 0 || c.stuck > 0.5) this.hide(c);
          break;
        }
        case 'hide': {
          // Pressed flat in its crevice, eyes folded away, then peeking.
          c.timer -= dt;
          flatten = 0.85;
          eyes = c.timer < 1.5 ? 0.6 : 0;
          if (c.timer < 0.6 && p && dHand < 0.35) c.timer = 1.5;
          if (c.timer <= 0) this.resume(c);
          break;
        }
        case 'clamp': {
          // Gripping the rock while the wave goes over.
          flatten = 1;
          eyes = 0.2;
          c.timer -= dt;
          if (c.timer <= 0) {
            c.mode = 'shake';
            c.timer = 0.6;
          }
          break;
        }
        case 'shake':
          shake = 1;
          eyes = 0.8;
          c.timer -= dt;
          if (c.timer <= 0) {
            if (c.after === 'hide') this.hide(c);
            else this.resume(c);
          }
          break;
      }

      // Steering and stepping.
      const old = c.heading;
      const turning = wrapAngle(want - c.heading);
      c.heading = wrapAngle(c.heading + clamp(turning, -turnRate * dt, turnRate * dt));
      c.turnRate = lerp(c.turnRate, wrapAngle(c.heading - old) / Math.max(dt, 1e-4), damp(12, dt));
      c.speed = lerp(c.speed, speed, damp(accel, dt));
      // Round an anemone or an urchin in the way, not through it.
      const [nx, nz] = slide(this.h, c.x, c.z, c.x + Math.cos(c.travel) * c.speed * dt, c.z + Math.sin(c.travel) * c.speed * dt, c.w * 0.5, 0, c.moved);
      let mx = 0;
      let mz = 0;
      if (c.speed > 1e-4 && (nx !== c.x || nz !== c.z) && this.walkable(nx, nz)) {
        mx = nx - c.x;
        mz = nz - c.z;
        c.x = nx;
        c.z = nz;
      } else if (c.speed > 1e-4) {
        c.speed = 0;
        if (c.mode === 'walk') this.resume(c);
        else if (c.mode === 'dash') this.hide(c);
        else if (c.mode === 'retreat') {
          c.mode = 'display';
          c.timer = 2;
        }
      }
      c.moved[0] = mx;
      c.moved[1] = mz;
      // Crabs keep a little apart.
      for (const o of this.all) {
        if (o === c) continue;
        const ox = c.x - o.x;
        const oz = c.z - o.z;
        const d = Math.hypot(ox, oz);
        const room = (c.w + o.w) * 0.85;
        if (d < room && d > 1e-5) {
          const push = (room - d) * 0.5;
          const px = c.x + (ox / d) * push;
          const pz = c.z + (oz / d) * push;
          if (this.walkable(px, pz)) {
            c.x = px;
            c.z = pz;
          }
        }
      }

      // The gait: each planted foot moves back exactly as far as the body
      // goes forward, so the phase follows the distance walked.
      const ch = Math.cos(c.heading);
      const sh = Math.sin(c.heading);
      const vx = mx / Math.max(dt, 1e-4);
      const vz = mz / Math.max(dt, 1e-4);
      c.vel[0] = lerp(c.vel[0], (vx * ch + vz * sh) / c.w, damp(14, dt));
      c.vel[1] = lerp(c.vel[1], (-vx * sh + vz * ch) / c.w, damp(14, dt));
      const motion = Math.max(Math.hypot(c.vel[0], c.vel[1]), Math.abs(c.turnRate) * 0.9);
      c.stride = clamp(0.26 + (0.55 * c.speed) / 0.8, 0.26, 0.8);
      c.phase = (c.phase + (motion * dt * DUTY) / c.stride) % 1000;
      c.stepping = lerp(c.stepping, motion > 0.04 ? 1 : 0, damp(motion > 0.04 ? 10 : 4, dt));

      // Poses.
      c.feed = lerp(c.feed, feed, damp(feed > c.feed ? 2 : 4, dt));
      c.feedPhase = (c.feedPhase + dt * 0.55 * c.feed) % 1000;
      c.threat = lerp(c.threat, threat, damp(threat > c.threat ? 4 : 1.5, dt));
      c.flatten = lerp(c.flatten, flatten, damp(flatten > c.flatten ? 9 : 2, dt));
      c.eyes = lerp(c.eyes, eyes, damp(eyes < c.eyes ? 14 : 3, dt));
      c.dash = lerp(c.dash, dash, damp(8, dt));
      c.shake = lerp(c.shake, shake, damp(12, dt));
      // Eyes flick about, or stay on the hand.
      c.lookTimer -= dt;
      if (lookAt !== null) c.lookGoal = clamp(wrapAngle(lookAt - c.heading), -0.6, 0.6);
      else if (c.lookTimer <= 0) {
        c.lookTimer = 0.5 + h.random() * 1.8;
        c.lookGoal = (h.random() - 0.5) * 1.1;
      }
      c.look = lerp(c.look, c.lookGoal, damp(14, dt));

      this.settle(c, dt);
      this.ripple(c, dt);
    }
    this.pack();
  }

  /** Sets the body on the rock: high enough to clear every bump under it. */
  private settle(c: ShoreCrab, dt: number) {
    const g = this.h.ground;
    const n = g.normal(c.x, c.z, c.w * 1.2);
    const clearance = lerp(lerp(0.34, 0.46, c.threat), 0.2, c.flatten);
    let y = g.height(c.x, c.z) + clearance * c.w;
    // The carapace's edge sits about 0.05 widths below its rim.
    for (let k = 0; k < 4; k++) {
      const a = c.heading + Math.PI / 4 + (k * Math.PI) / 2;
      const dx = Math.cos(a) * c.w * 0.42;
      const dz = Math.sin(a) * c.w * 0.42;
      const plane = -(n[0] * dx + n[2] * dz) / n[1];
      y = Math.max(y, g.height(c.x + dx, c.z + dz) - plane + c.w * 0.06);
    }
    c.y = lerp(c.y, y, damp(12, dt));
    const up: Vec3 = [lerp(c.up[0], n[0], damp(6, dt)), lerp(c.up[1], n[1], damp(6, dt)), lerp(c.up[2], n[2], damp(6, dt))];
    const l = Math.hypot(...up) || 1;
    c.up = [up[0] / l, up[1] / l, up[2] / l];
  }

  /** Little rings on the water where it breaks the surface. */
  private ripple(c: ShoreCrab, dt: number) {
    c.dropTimer -= dt;
    if (c.dropTimer > 0 || Math.abs(c.y) > c.w * 0.35) return;
    if (c.speed > 0.25) {
      this.h.drops.push([c.x, c.z, 0.014, 0.0005 * c.speed]);
      c.dropTimer = 0.09;
    } else if (c.speed > 0.03 && c.stepping > 0.5) {
      this.h.drops.push([c.x + (this.h.random() - 0.5) * c.w, c.z + (this.h.random() - 0.5) * c.w, 0.008, 0.00018]);
      c.dropTimer = 0.35 + this.h.random() * 0.3;
    } else if (c.feed > 0.8 && c.y < c.w * 0.2) {
      // The claws pick at the water's edge.
      const ax = c.x + Math.cos(c.heading) * c.w * 0.75;
      const az = c.z + Math.sin(c.heading) * c.w * 0.75;
      if (this.h.ground.height(ax, az) < 0.002) this.h.drops.push([ax, az, 0.006, 0.00012]);
      c.dropTimer = 0.9 + this.h.random() * 0.8;
    } else c.dropTimer = 0.3;
  }

  private freeze(c: ShoreCrab) {
    c.mode = 'freeze';
    c.timer = 0;
    c.calmFor = 0;
  }

  /** Back to grazing where it is. */
  private resume(c: ShoreCrab) {
    c.mode = 'graze';
    c.timer = 1.5 + this.h.random() * 3;
  }

  private walkTo(c: ShoreCrab, t: Point) {
    c.mode = 'walk';
    c.target = t;
    c.timer = lerp(0.8, 2, this.h.random());
    c.pause = lerp(0.4, 1.2, this.h.random());
  }

  private hide(c: ShoreCrab) {
    c.mode = 'hide';
    c.timer = 3 + this.h.random() * 2.5;
  }

  private startle(c: ShoreCrab, from: Point) {
    if (c.mode === 'dash' || c.mode === 'clamp') return;
    c.mode = 'dash';
    c.timer = 2.5;
    c.away = from;
    // Off to a crevice or down into deeper water, over rock it can walk on,
    // and not one an urchin or an anemone already has.
    c.target = this.h.escape(c.x, c.z, from, -0.06, 0.3, 0.8, (x, z) => clearOf(this.h, x, z, c.w * 0.5));
    c.travel = Math.atan2(c.target[1] - c.z, c.target[0] - c.x);
    c.best = Infinity;
    c.stuck = 0;
  }

  /** Crabs go sideways: the heading square to `travel` nearest the one it has. */
  private sideways(c: ShoreCrab, travel: number) {
    const a = travel - Math.PI / 2;
    const b = travel + Math.PI / 2;
    return Math.abs(wrapAngle(a - c.heading)) < Math.abs(wrapAngle(b - c.heading)) ? a : b;
  }

  /** A way back from the hand at a slant, whichever side is open. */
  private backOff(c: ShoreCrab, away: number) {
    const side = c.seed % 2 < 1 ? 1 : -1;
    for (const off of [1.0 * side, -1.0 * side, 0.4 * side, -0.4 * side]) {
      const a = away + off;
      if (this.walkable(c.x + Math.cos(a) * 0.06, c.z + Math.sin(a) * 0.06)) return a;
    }
    return away;
  }

  /**
   * Rock a crab can walk on: not dry and high, not deep, not a sheer cliff.
   * They scramble up and down steep faces, though they only stop on gentle
   * ones.
   */
  private walkable(x: number, z: number) {
    if (Math.abs(x) > 2.45 || z < -1.0 || z > 1.8) return false;
    const g = this.h.ground;
    const ht = g.height(x, z);
    return ht < 0.075 && ht > -0.45 && g.normal(x, z, 0.03)[1] > 0.35;
  }

  /** Somewhere along its stretch of the waterline, with a clear way there. */
  private wander(c: ShoreCrab, night: number): Point | null {
    const h = this.h;
    const g = h.ground;
    const range = lerp(0.45, 0.8, night);
    for (let t = 0; t < 16; t++) {
      const a = h.random() * Math.PI * 2;
      const r = h.random() * range;
      const x = c.home[0] + Math.cos(a) * r;
      const z = c.home[1] + Math.sin(a) * r;
      const d = Math.hypot(x - c.x, z - c.z);
      if (d < 0.08) continue;
      const ht = g.height(x, z);
      if (ht < -0.09 || ht > 0.05 || g.normal(x, z, 0.04)[1] < 0.75 || !clearOf(h, x, z, c.w)) continue;
      let clear = pathClear(h, c.x, c.z, x, z, c.w * 0.5);
      for (let s = 1; s <= 6 && clear; s++) clear = this.walkable(lerp(c.x, x, s / 6), lerp(c.z, z, s / 6));
      if (clear) return [x, z];
    }
    return null;
  }

  /**
   * A spot at the waterline, near an edge, with water close by and the others
   * well apart. Where the shore is crowded, the later crabs settle for less
   * room rather than somewhere they could never walk from.
   */
  private findHome(): Point {
    const h = this.h;
    const g = h.ground;
    const passes: [apart: number, room: number, wet: boolean][] = [
      [0.6, 0.12, true],
      [0.4, 0.1, true],
      [0.25, 0.08, false],
    ];
    for (const [apart, room, wet] of passes) {
      let best: Point | null = null;
      let score = -Infinity;
      for (let t = 0; t < 40; t++) {
        const p = h.rockPoint(-0.06, 0.045, 300, (x, z) => {
          if (g.normal(x, z, 0.04)[1] < 0.8) return false;
          if (this.all.some((c) => Math.hypot(c.home[0] - x, c.home[1] - z) < apart)) return false;
          return clearOf(h, x, z, room) && (!wet || h.near(x, z, -0.1, 0.3));
        });
        if (!p) continue;
        const sc = h.walls(p[0], p[1], 0.2, 0.05) * 0.5 - Math.abs(g.height(...p) + 0.01) * 20 + h.random();
        if (sc > score) {
          score = sc;
          best = p;
        }
      }
      if (best) return best;
    }
    return h.rockPoint(-0.08, 0.045, 600, (x, z) => clearOf(h, x, z, 0.08)) ?? h.rockPoint(-0.12, 0.05) ?? h.poolPoint(0.02) ?? [0, 0.5];
  }


  private pack() {
    const out = this.kind.data;
    this.all.forEach((c, i) => {
      out.set(
        [
          c.x, c.y, c.z, c.heading,
          ...c.up, c.w,
          c.seed, c.variety, c.phase, c.stride,
          c.vel[0], c.vel[1], c.turnRate, c.stepping,
          c.threat, c.flatten, c.eyes, c.look,
          c.feedPhase, c.feed, c.shake, c.dash,
        ],
        i * FLOATS,
      );
    });
  }
}

export const shoreCrab: SpeciesDef = {
  label: 'shore crabs',
  code,
  mesh,
  count: COUNTS.shoreCrabs,
  floats: FLOATS,
  make: (kind, habitat) => new ShoreCrabs(kind, habitat),
};
