// Octopuses: a gloomy octopus and a little blue-ringed one, each with a den
// in the rock. They sit, breathe and change colour; prowl (more at night);
// come over to a still hand and reach an arm up to it; and when startled,
// blanch, ink and jet away mantle-first, then flatten dark against the rock.

import { COUNTS } from '../config';
import { gridPart, type Kind, type MeshData } from '../kind';
import { clamp, damp, lerp, wrapAngle, type Vec3 } from '../math';
import code from '../shaders/octopus.wgsl?raw';
import { clearOf, exitPoint, slide, stepClear } from './footprints';
import type { Habitat, Point, Senses, Species } from './habitat';
import type { SpeciesDef } from './registry';

type Mode = 'den' | 'crawl' | 'curious' | 'jet' | 'hide';

interface Octopus {
  x: number;
  y: number;
  z: number;
  heading: number;
  up: Vec3;
  R: number;
  L: number;
  variety: number;
  seed: number;
  mode: Mode;
  timer: number;
  /** Seconds a crawl has been blocked. */
  stall: number;
  /** Its last step. */
  moved: [number, number];
  den: Point;
  target: Point;
  speed: number;
  lift: number;
  jet: number;
  jetAge: number;
  flatten: number;
  mood: number;
  flash: number;
  alarm: number;
  reach: number;
  reachArm: number;
  reachTarget: Vec3;
  breathe: number;
  pant: number;
  coil: number;
  crawlPhase: number;
  crawl: number;
  papillae: number;
  dropTimer: number;
  inked: number;
}

const FLOATS = 28;
const ARM_ANGLES = [0.32, 1.06, 1.8, 2.54, -0.32, -1.06, -1.8, -2.54];

function mesh(): MeshData {
  const v: number[] = [];
  const i: number[] = [];
  gridPart(v, i, 0, 40, 24, true);
  for (let k = 1; k <= 8; k++) gridPart(v, i, k, 40, 8, true);
  return { vertices: new Float32Array(v), indices: new Uint32Array(i) };
}

class Octopuses implements Species {
  private all: Octopus[] = [];

  constructor(
    readonly kind: Kind,
    private readonly h: Habitat,
  ) {
    const g = h.ground;
    for (let k = 0; k < kind.capacity; k++) {
      const variety = k % 2;
      // Each takes a den well apart from the others', and out from under the anemones.
      const apart = h.shelters.filter((s) => this.all.every((o) => Math.hypot(o.den[0] - s[0], o.den[1] - s[1]) > 0.9));
      const open = apart.filter((s) => clearOf(h, s[0], s[1], 0.1));
      const dens = open.length ? open : apart;
      const den = dens.length ? dens[Math.floor(h.random() * dens.length)] : (h.poolPoint(0.12) ?? [0, 0.5]);
      const R = variety === 0 ? lerp(0.085, 0.1, h.random()) : lerp(0.048, 0.056, h.random());
      this.all.push({
        x: den[0],
        y: g.height(...den),
        z: den[1],
        heading: h.random() * Math.PI * 2,
        up: g.normal(den[0], den[1], 0.08),
        R,
        L: R * (variety === 0 ? 2.9 : 2.6),
        variety,
        seed: h.random() * 50,
        mode: 'den',
        timer: 4 + h.random() * 10,
        stall: 0,
        moved: [0, 0],
        den,
        target: den,
        speed: 0,
        lift: 0.3,
        jet: 0,
        jetAge: 0,
        flatten: 0,
        mood: 0,
        flash: 0,
        alarm: 0,
        reach: 0,
        reachArm: 0,
        reachTarget: [den[0], 0, den[1]],
        breathe: h.random() * 6,
        pant: 0,
        coil: 0.6,
        crawlPhase: 0,
        crawl: 0,
        papillae: 0.3,
        dropTimer: 0,
        inked: 0,
      });
    }
  }

  get curious() {
    return this.all.some((o) => o.mode === 'curious' && o.reach > 0.5);
  }

  touch(at: Point, strength: number) {
    for (const o of this.all) {
      const d = Math.hypot(o.x - at[0], o.z - at[1]);
      if (d < (o.mode === 'hide' ? 0.3 : 0.5) * Math.max(strength, 0.6)) this.startle(o, at);
    }
  }

  onSurge() {}

  update(dt: number, senses: Senses) {
    const h = this.h;
    const g = h.ground;
    const p = senses.pointer;
    const handOverWater = !!p && g.height(...p) < -0.06;
    // Only the nearest calm octopus answers a still hand.
    let answering: Octopus | null = null;
    if (p && handOverWater && senses.stillFor > 1.2) {
      let best = 1.1;
      for (const o of this.all) {
        if (o.mode === 'jet' || o.mode === 'hide') continue;
        const d = Math.hypot(o.x - p[0], o.z - p[1]);
        if (d < best) {
          best = d;
          answering = o;
        }
      }
    }

    for (const o of this.all) {
      if (p && senses.speed > 0.6 && o.mode !== 'jet' && o.mode !== 'hide' && Math.hypot(o.x - p[0], o.z - p[1]) < 0.6) this.startle(o, p);

      if (o === answering && o.mode !== 'curious') {
        o.mode = 'curious';
        o.dropTimer = 0.6;
      } else if (o.mode === 'curious' && o !== answering) {
        o.mode = 'crawl';
        o.target = o.den;
        o.timer = 20;
      }

      let speed = 0;
      let lift = 0.25;
      let mood = 0.18 * Math.sin(h.time * 0.11 + o.seed);
      let papillae = 0.35;
      let coil = 0.6;
      let flatten = 0;
      let reach = 0;
      let turnRate = 1.6;
      let want = o.heading;
      const toTarget = Math.atan2(o.target[1] - o.z, o.target[0] - o.x);
      const dist = Math.hypot(o.target[0] - o.x, o.target[1] - o.z);

      switch (o.mode) {
        case 'den':
          o.timer -= dt * (1 + h.night * 2);
          if (o.timer <= 0) {
            o.mode = 'crawl';
            o.timer = 12 + h.random() * 10;
            o.target = this.forage(o);
          }
          break;
        case 'crawl':
          speed = 0.07 + h.night * 0.03;
          lift = 0.45;
          coil = 0.35;
          papillae = 0.15;
          want = h.clearWay(o.x, o.z, toTarget, o.L * 0.6, 0.06);
          o.timer -= dt;
          if (dist < 0.05) {
            if (Math.hypot(o.den[0] - o.x, o.den[1] - o.z) < 0.08) {
              o.mode = 'den';
              o.timer = 8 + h.random() * 14;
            } else {
              o.target = o.timer > 0 && h.random() < 0.6 ? this.forage(o) : o.den;
            }
          } else if (o.timer < -20 && clearOf(h, o.x, o.z, o.R * 0.4)) {
            // Long overdue and still not home: it makes a new den where it is.
            o.den = [o.x, o.z];
            o.mode = 'den';
            o.timer = 8 + h.random() * 14;
          }
          break;
        case 'curious': {
          const hx = p![0];
          const hz = p![1];
          const dh = Math.hypot(hx - o.x, hz - o.z);
          const stand = o.L * 0.8;
          want = Math.atan2(hz - o.z, hx - o.x);
          if (dh > stand + 0.03) {
            const t: Point = [hx - ((hx - o.x) / dh) * stand, hz - ((hz - o.z) / dh) * stand];
            // It comes no closer than the edge of an anemone or an urchin, and reaches from there.
            if (stepClear(h, o.x, o.z, t[0], t[1], o.R * 0.4, 0.03)) {
              o.target = t;
              speed = 0.11;
            }
          }
          lift = 0.9;
          papillae = 0.65;
          mood = 0.12;
          coil = 0.45;
          reach = clamp(1.6 - (dh - stand) * 8, 0, 1);
          o.reachTarget = [hx, -0.015, hz];
          o.reachArm = this.armToward(o, want);
          if (reach > 0.8 && Math.hypot(hx - o.x, hz - o.z) < o.L * 1.15) {
            o.dropTimer -= dt;
            if (o.dropTimer <= 0) {
              o.dropTimer = 0.7 + h.random() * 0.6;
              h.drops.push([hx + (h.random() - 0.5) * 0.02, hz + (h.random() - 0.5) * 0.02, 0.008, 0.0005]);
            }
          }
          break;
        }
        case 'jet': {
          o.jetAge += dt;
          speed = 0.3 + 1.0 * Math.exp(-o.jetAge / 0.45);
          // It travels mantle-first: its arms trail toward where it came from.
          want = h.clearWay(o.x, o.z, toTarget, o.L * 0.8, 0.06) + Math.PI;
          turnRate = 14;
          mood = 1;
          papillae = 0;
          coil = 0.15;
          lift = 1;
          if (o.variety === 0 && o.inked < 3 && o.jetAge > o.inked * 0.11) this.ink(o, toTarget);
          if (dist < 0.06 || o.jetAge > 1.6) {
            // It never comes down on an anemone or an urchin: on a little
            // further, to the nearest open rock, and that is its new den.
            const open = clearOf(h, o.x, o.z, o.R * 0.4);
            const out = open ? null : exitPoint(h, o.x, o.z, o.R * 0.4, (x, z) => g.inPool(x, z, 0.08));
            if (out && o.jetAge < 2.6) o.target = out;
            else {
              o.mode = 'hide';
              o.timer = 7 + h.random() * 5;
              o.den = out ?? [o.x, o.z];
            }
          }
          break;
        }
        case 'hide':
          flatten = 1;
          mood = -0.75;
          papillae = 1;
          coil = 0.9;
          lift = 0;
          o.timer -= dt;
          if (o.timer <= 0) {
            o.mode = 'den';
            o.timer = 3 + h.random() * 5;
          }
          break;
      }

      // Steering and moving.
      const turning = wrapAngle(want - o.heading);
      if (speed > 0 || o.mode === 'curious') o.heading = wrapAngle(o.heading + clamp(turning, -turnRate * dt, turnRate * dt));
      o.speed = lerp(o.speed, speed, damp(o.mode === 'jet' ? 20 : 3, dt));
      // Jetting, and gliding to a stop after, it goes mantle-first.
      const travel = o.mode === 'jet' || o.mode === 'hide' ? o.heading + Math.PI : o.heading;
      // Jetting, it only moves once it has turned round.
      const go = o.mode === 'jet' ? clamp(1 - Math.abs(turning) / 1.2, 0, 1) : clamp(1 - Math.abs(turning) / 2, 0.2, 1);
      const step = o.speed * go * dt;
      let nx = o.x + Math.cos(travel) * step;
      let nz = o.z + Math.sin(travel) * step;
      // On the rock it goes round an anemone or an urchin, though it flows
      // over a fan worm (which snaps shut as it comes).
      if (o.mode !== 'jet') [nx, nz] = slide(h, o.x, o.z, nx, nz, o.R * 0.4, 0.03, o.moved);
      const blocked = step > 1e-6 && nx === o.x && nz === o.z;
      o.stall = blocked ? o.stall + dt : 0;
      const moves = g.inPool(nx, nz, 0.06) && !blocked;
      o.moved[0] = moves ? nx - o.x : 0;
      o.moved[1] = moves ? nz - o.z : 0;
      if (moves) {
        o.x = nx;
        o.z = nz;
        o.crawlPhase += (step / o.L) * 9;
      } else if (o.mode === 'crawl' && (!blocked || o.stall > 0.6)) {
        // Hemmed in: home, or if it was going home, somewhere else first.
        o.target = Math.hypot(o.target[0] - o.den[0], o.target[1] - o.den[1]) > 0.01 ? o.den : this.forage(o);
        o.stall = 0;
      } else if (o.mode === 'jet') {
        o.jetAge = Math.max(o.jetAge, 1.6);
      }

      o.jet = lerp(o.jet, o.mode === 'jet' && o.jetAge < 1.3 ? 1 : 0, damp(o.mode === 'jet' ? 9 : 2.5, dt));
      o.crawl = lerp(o.crawl, o.speed > 0.02 && o.mode !== 'jet' ? 1 : 0, damp(3, dt));
      o.lift = lerp(o.lift, lift, damp(2, dt));
      o.flatten = lerp(o.flatten, flatten, damp(flatten > o.flatten ? 4 : 1, dt));
      o.mood = lerp(o.mood, mood, damp(mood > o.mood + 0.3 ? 12 : 1.2, dt));
      o.papillae = lerp(o.papillae, papillae, damp(2, dt));
      o.coil = lerp(o.coil, coil, damp(1.5, dt));
      o.reach = lerp(o.reach, reach, damp(reach > o.reach ? 1.4 : 3, dt));
      // The blue rings pulse while it is alarmed, and glimmer when curious.
      o.alarm = Math.max(0, o.alarm - dt);
      o.flash = Math.max(0, o.flash - dt * 0.9);
      if (o.variety === 1 && o.alarm > 0 && o.flash < 0.2) o.flash = 1;
      if (o.variety === 1 && o.mode === 'curious') o.flash = Math.max(o.flash, 0.15);
      o.pant = Math.max(0, o.pant - dt * 0.1);
      o.breathe += dt * (1.9 + o.pant * 4);

      const ground = g.height(o.x, o.z);
      const rest = ground + o.R * 0.18 * (1 - o.flatten * 0.5);
      const swim = Math.max(rest, ground * 0.45);
      o.y = lerp(o.y, lerp(rest, swim, o.jet), damp(o.mode === 'jet' ? 8 : 3, dt));
      const n = g.normal(o.x, o.z, o.R * 1.5);
      const up: Vec3 = [lerp(n[0], 0, o.jet), lerp(n[1], 1, o.jet), lerp(n[2], 0, o.jet)];
      const l = Math.hypot(...up) || 1;
      o.up = [up[0] / l, up[1] / l, up[2] / l];

      // Crawling, it hunts; reaching for a hand it is intent on the hand, and
      // only a fish that swims right into it takes fright.
      if (o.mode === 'crawl') h.hunters.push({ x: o.x, z: o.z, reach: o.L * 1.1 });
      else if (o.mode === 'curious') h.hunters.push({ x: o.x, z: o.z, reach: o.R * 2 });
      else if (o.mode === 'jet') h.hunters.push({ x: o.x, z: o.z, reach: o.R * 4 });
    }
    this.pack();
  }

  private startle(o: Octopus, from: Point) {
    if (o.mode === 'jet') return;
    o.mode = 'jet';
    o.jetAge = 0;
    o.inked = 0;
    o.pant = 1;
    o.flash = 1;
    o.alarm = 4;
    o.mood = 1;
    o.target = this.h.escape(o.x, o.z, from, 0.07, 0.45, 0.9, (x, z) => clearOf(this.h, x, z, o.R * 0.4));
  }

  /** A smoke screen: puffs left along the start of the escape. */
  private ink(o: Octopus, escape: number) {
    const size = o.R * (o.inked === 0 ? 1.1 : 0.75);
    const back = -0.12;
    this.h.ink.puff(o.x, Math.min(o.y + o.R * 0.5, -o.R * 0.5), o.z, Math.cos(escape) * back, Math.sin(escape) * back, size, o.inked === 0 ? 1 : 0.7, 0);
    o.inked++;
  }

  /** Somewhere nearby to poke about. */
  private forage(o: Octopus): Point {
    const h = this.h;
    for (let t = 0; t < 30; t++) {
      const a = h.random() * Math.PI * 2;
      const r = 0.25 + h.random() * 0.55;
      const x = o.den[0] + Math.cos(a) * r;
      const z = o.den[1] + Math.sin(a) * r;
      if (h.ground.inPool(x, z, 0.08) && clearOf(h, x, z, o.R)) return [x, z];
    }
    return o.den;
  }

  /** The arm whose resting direction is closest to this heading. */
  private armToward(o: Octopus, angle: number) {
    let best = 0;
    let off = Infinity;
    ARM_ANGLES.forEach((a, k) => {
      const d = Math.abs(wrapAngle(angle - (o.heading + a)));
      if (d < off) {
        off = d;
        best = k;
      }
    });
    return best;
  }

  private pack() {
    const out = this.kind.data;
    this.all.forEach((o, i) => {
      out.set(
        [
          o.x, o.y, o.z, o.heading,
          ...o.up, o.R,
          o.L, o.lift, o.jet, o.flatten,
          o.seed, o.variety, o.mood, o.flash,
          ...o.reachTarget, o.reach,
          o.reachArm, o.breathe, o.coil, o.crawlPhase,
          o.crawl, o.papillae, 0, 0,
        ],
        i * FLOATS,
      );
    });
  }
}

export const octopus: SpeciesDef = {
  label: 'octopus',
  code,
  mesh,
  count: COUNTS.octopus,
  floats: FLOATS,
  make: (kind, habitat) => new Octopuses(kind, habitat),
};
